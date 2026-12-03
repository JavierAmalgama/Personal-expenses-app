# Sesión 6 — STI vs composición + transacciones

Cierra **P14** (STI y composición) y **P6** (transacciones desde el framework).

## Parte 1 — STI vs composición para `Movement`

Un movimiento es un **gasto** o un **ingreso**. Comparten casi todo (fecha, monto, moneda, categoría, medio de pago), pero cada uno tiene reglas propias:

| | `Expense` | `Income` |
|---|---|---|
| `offset_data` | prohibido | opcional: es lo que lo convierte en reintegro |
| `reimbursed_amount` | acumulado de sus reintegros | no aplica (queda en 0) |
| Callbacks | — | al guardarse o borrarse, recalcula el acumulado del gasto |

### Las dos opciones

**STI (elegida).** Una sola tabla `movements` con una columna `type` (`"Expense"` / `"Income"`). Rails instancia la subclase correcta al leer (`Movement.find(id)` devuelve un `Expense` o un `Income`).

```ruby
class Movement < ApplicationRecord   # lo compartido
class Expense < Movement              # validates :offset_data, absence: true
class Income  < Movement              # validación de offset_data + sync del gasto
```

**Composición.** Un solo modelo con `enum :kind` y el comportamiento en módulos (`include Offsettable`) que se activan con `if: :income?`. Es como estaba antes de esta sesión.

### Por qué STI

- **Las reglas viven en la clase que las tiene.** Antes, `offset_data_is_valid` empezaba con `return ... unless income?`. Ahora está en `Income` y `Expense` declara la regla contraria. No quedan condicionales por tipo.
- **Asociaciones y queries con nombre propio:** `user.expenses`, `Income.offsetting(...)`. Antes era `user.movements.where(kind: "expense")`.
- **Las columnas son casi todas compartidas.** El costo clásico de STI (muchas columnas NULL que solo usa una subclase) acá es chico: solo `offset_data` (de Income) y `reimbursed_amount` (de Expense).
- **El API no cambió.** El cliente sigue mandando y recibiendo `kind`. `Movement::KINDS` traduce `"income"` ↔ `Income`, y `Movement#kind` lo deriva de `type`. La columna `kind` se eliminó porque era redundante con `type` (dos fuentes de verdad para lo mismo, ver sesión 4).

### Lo que se resigna

- **Cambiar de tipo es más incómodo.** Pasar un gasto a ingreso ya no es cambiar un string: el controller hace `movement.becomes!(Income)`, que crea otra instancia con otra clase (y otras validaciones) sobre la misma fila.
- **Columnas compartidas aunque no apliquen.** Un `Income` tiene `reimbursed_amount = 0` y un `Expense` tiene `offset_data = NULL`. Postgres no puede impedir que alguien escriba `offset_data` en un gasto con SQL directo; eso lo valida Rails.
- **La base no se puede instanciar.** `Movement.new` no tiene `type`, así que `kind_is_known` lo rechaza. El controller lo usa a propósito: un `kind` inválido en el POST cae en `Movement` y devuelve `validation_failed` junto con los demás errores, igual que antes.
- **`categories.kind` sigue siendo un enum.** Las categorías no tienen comportamiento distinto por tipo; ahí STI no aportaría nada.

### ¿Y si agregamos `transfer`?

Una transferencia entre cuentas propias no es ni gasto ni ingreso: necesita cuenta origen y destino, no suma al total del mes y no tiene categoría.

- **Con STI:** `class Transfer < Movement` con sus validaciones, y una entrada más en `KINDS`. Lo que es exclusivo de `Transfer` queda aislado en su clase. El costo: las columnas nuevas (`from_account_id`, `to_account_id`) quedan NULL en todos los gastos e ingresos. Además, las validaciones de `Movement` que no aplican (como `category_is_compatible`) habría que sacarlas a las subclases. Si `Transfer` comparte poco con el resto, conviene una **tabla propia** en vez de forzarla en la jerarquía.
- **Con composición:** se agrega `transfer` al enum (y al enum de Postgres con una migración) y un concern `Transferable`. El problema son los lugares que asumen dos valores: cada `if income?` / `else` que significaba "es gasto" ahora puede ser una transferencia. Hay que revisarlos uno por uno, y el compilador no avisa.

Resumen: con STI el tipo nuevo se **agrega** (clase nueva); con composición se **modifica** lo existente (condicionales). STI escala mejor mientras los tipos compartan columnas; cuando dejan de compartirlas, ninguna de las dos alcanza y corresponde otra tabla.

## Parte 2 — Reintegro transaccional

### El problema

Un reintegro (`POST /movements/:id/reimbursements`) tiene **dos escrituras** que tienen que quedar consistentes:

1. Insertar el `Income` con `offset_data → { target_type: "movement", target_id: <gasto>, amount }`.
2. Actualizar `expenses.reimbursed_amount` (acumulado denormalizado, para no recalcular la suma en cada listado).

Si la 1 queda y la 2 falla, el gasto muestra un acumulado que no coincide con sus reintegros.

### La solución: `CreateReimbursement`

```ruby
Movement.transaction do
  @expense.lock!                                   # SELECT ... FOR UPDATE
  raise ReimbursementExceedsExpenseError ... if over_the_total?
  Income.create!(income_attributes)                # escritura 1 + callback → escritura 2
end
```

- **Todo con excepciones.** `create!` y `update!` lanzan `ActiveRecord::RecordInvalid`; el tope lanza `ReimbursementExceedsExpenseError` (un `ApiError`, 422). Cualquier excepción que salga del bloque hace `ROLLBACK` y sigue hasta `ErrorHandling`, que la convierte en la respuesta HTTP. Con `save` (que devuelve `false`) la transacción **no** se revertiría sola.
- **La escritura 2 está en un callback de `Income`** (`after_save` / `after_destroy` → `Expense#recalculate_reimbursed_amount!`). Rails corre cada `save`/`destroy` dentro de una transacción, así que el callback queda en la misma transacción que el insert. Por eso el acumulado se mantiene bien también al **editar** o **borrar** un reintegro por los endpoints genéricos, no solo al crearlo por el endpoint nuevo.
- **El acumulado se recalcula, no se incrementa:** `reimbursements.offset_amount_sum` suma desde el JSON (usa el índice GIN de la sesión 5). Si algo queda desfasado, el próximo cambio lo corrige.
- **El tope y la moneda también se validan en `Income`**, no solo en el service. Así un `PATCH`/`POST /movements` genérico con `offset_data` no puede pasar el total del gasto ni reintegrar en otra moneda (nunca se suman monedas distintas). Esa validación hace `Expense.lock.find`, y como Rails corre las validaciones dentro de la transacción del `save`, el lock vale en todos los caminos. El service mantiene su chequeo previo solo para devolver un error más claro (`reimbursement_exceeds_expense`). El endpoint ya no acepta `currency`: siempre usa la del gasto.
- **Del lado del gasto también:** un `Expense` con reintegros no puede bajar su monto por debajo de lo reintegrado (con el mismo lock de fila), ni cambiar de moneda, ni convertirse en ingreso con `becomes!`.
- **Borrar un gasto borra sus reintegros** (`before_destroy` con `delete_all`, dentro de la misma transacción del `destroy`). Si el gasto no se puede borrar, se revierte todo y los reintegros quedan. Así ningún reintegro queda apuntando a un gasto que no existe.
- **Editar el monto de un reintegro total** (`offset_data.amount == amount`) actualiza también `offset_data.amount` (`before_validation :follow_amount_in_offset`), y con eso el acumulado del gasto. Un reintegro parcial conserva su offset.
- **Lock pesimista.** Sin `lock!`, dos requests simultáneos pueden leer `reimbursed_amount = 7000` sobre un gasto de 10000, ver cada uno que entran 3000 y terminar en 13000. Con `FOR UPDATE`, el segundo espera a que el primero haga commit y lee el valor nuevo. `lock!` además recarga el registro, así que el tope se chequea contra el dato fresco.

### Transacciones anidadas

`spec/models/transactions_spec.rb` lo deja probado:

| Caso | Resultado |
|------|-----------|
| Excepción sale del bloque | rollback de todo, la excepción se propaga |
| `raise ActiveRecord::Rollback` | rollback de todo, la excepción **no** se propaga |
| `transaction` dentro de otra + `Rollback` adentro | **no** deshace nada: el bloque interno se unió a la externa y el `Rollback` se tragó |
| `transaction(requires_new: true)` + `Rollback` adentro | crea un `SAVEPOINT`: se deshace solo lo interno |

Esto explica por qué el callback funciona: el `create!` abre su propia transacción, pero como ya hay una abierta, se **une** a la del service. Una excepción en el callback sale de los dos bloques y revierte todo.

### Evidencia

- `spec/services/create_reimbursement_spec.rb`:
  - **Rollback forzado:** se stubea `Expense#recalculate_reimbursed_amount!` para que lance una excepción. Se verifica que el `Income`, que ya se había insertado, no queda persistido.
  - Tope excedido, income inválido y que se toma el lock.
- `spec/models/income_spec.rb`: el acumulado acompaña creación, edición, cambio de gasto y borrado. Si el gasto no se puede actualizar, el borrado del reintegro también se revierte.
- `spec/requests/reimbursements_controller_spec.rb`: 201, 404 (gasto ajeno o un ingreso), 422 (tope o validación) y 400.
