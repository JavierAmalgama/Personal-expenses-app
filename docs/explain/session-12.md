# Sesión 12 — Tests de integración + debugging

Cierra **P11** (tests de integración) y **P13** (herramientas de debugging).

## Qué cambia

- Los gastos tienen `net_amount`: lo que le costó al usuario, después de los reintegros y partido a la mitad si es `shared`. Es de solo lectura y en los ingresos viene `null`.
- `spec/integration/` tiene dos flujos completos que recorren la API como lo haría un cliente.
- `spec/support/api_flow.rb` trae los helpers de esos flujos (`sign_up`, `log_in`, `api_get`, `api_post`).

## Unit, request e integración

| Tipo | Qué prueba | Dónde |
|---|---|---|
| **Unit** | Una clase sola, sin HTTP. Es rápido y señala la línea exacta, pero no ve cómo se combinan las piezas. | `spec/models`, `spec/services`, `spec/serializers` |
| **Request** | **Un** endpoint: un request con su respuesta, status y forma. Acá además documentan la API (rswag). | `spec/requests` |
| **Integración** | **Un flujo de usuario**: varios requests encadenados, donde cada paso usa lo que devolvió el anterior (el token del login, el id creado). | `spec/integration` |

Los flujos también son request specs (`type: :request`), pero escritos en RSpec plano y no en rswag: rswag documenta un endpoint por spec, y un flujo no es un endpoint. Si estuvieran en rswag ensuciarían el Swagger.

Para que los flujos sean mantenibles:

- **Solo HTTP.** No hay `create :user` ni `create :expense`. El usuario se registra, se loguea y crea sus datos por la API, así que si cambia la forma de la respuesta del login, el flujo se rompe como se le rompería al frontend.
- **El estado viaja en las respuestas.** El token sale de `POST /session` y los ids salen de los `POST`. Nada se lee de la base.
- **Los helpers esconden el cómo, no el qué.** `log_in` guarda el token y `api_get` lo manda, y si el signup o el login fallan, el error muestra el body de la respuesta. Las expectativas del negocio quedan en el spec, no en el helper.
- **Un flujo por historia, con nombres de negocio.** Los casos borde de cada endpoint siguen en `spec/requests`; acá solo están los que dependen de la secuencia.

### Flujo 1: del signup al listado del mes (`signup_to_monthly_list_spec.rb`)

`POST /users` → `POST /session` → `POST /movements` → `GET /movements?month=2026-11`

- El gasto aparece en noviembre y no en diciembre.
- Con dos usuarios, cada uno ve solo lo suyo (el scoping probado de punta a punta).
- Sin login, el listado responde `401`.

### Flujo 2: gasto y reintegro (`expense_reimbursement_spec.rb`)

login → `POST /movements` (gasto de 10.000) → `POST /movements/:id/reimbursements` (4.000) → `GET /movements/:id`

- Sin `shared`, el neto es 6.000. Con `shared`, el neto es 3.000.
- El reintegro aparece en el listado del mes al lado del gasto, con su `offset_data`.
- Reintegrar más de lo que queda responde `422` y el gasto queda como estaba.

## El bug, paso a paso

### 1. La versión con el bug (commit `260f143`)

```ruby
def net_amount
    shared? ? amount / 2 - reimbursed_amount : amount - reimbursed_amount
end
```

Los unit specs probaban cada condición por separado, y los tres pasaban:

| shared | reintegrado | esperado | da |
|---|---|---|---|
| no | 0 | 10.000 | 10.000 ✅ |
| no | 4.000 | 6.000 | 6.000 ✅ |
| sí | 0 | 5.000 | 5.000 ✅ |

La suite entera quedó en verde (466 ejemplos).

### 2. El síntoma

El flujo 2 falla solo en el caso que combina las dos cosas:

```
1) Reimbursing an expense splits what is left after the reimbursement when the expense is shared
   Failure/Error: expect(api_get("/movements/#{expense['id']}")).to include("reimbursed_amount" => "4000.00", "net_amount" => "3000.00")
   Diff:
   -"net_amount" => "3000.00",
   +"net_amount" => "1000.00",
    "reimbursed_amount" => "4000.00",
   # ./spec/integration/expense_reimbursement_spec.rb:33
```

Cómo leerlo:

- La última línea del backtrace que es **nuestra** dice dónde explotó la expectativa (`:33`), no dónde está el bug. `config.filter_rails_from_backtrace!` saca los frames de Rails para que esa línea quede a la vista.
- El diff dice que `reimbursed_amount` está bien (`4000.00`). El reintegro y el `UPDATE` funcionan, así que el problema está en cómo se **calcula** el neto, no en cómo se guarda.

### 3. El breakpoint

Con la gema `debug` (ya está en el Gemfile; no hace falta `pry`):

```ruby
def net_amount
    debugger if shared?
    ...
```

```bash
bundle exec rspec spec/integration/expense_reimbursement_spec.rb:29
```

Frena dos veces: primero cuando se serializa la respuesta del `POST /movements` y después en el `GET` final. Lo que se ve en la consola:

```
(rdbg) bt 3
=>#0  Expense#net_amount at app/models/expense.rb:31
  #1  MovementSerializer#net_amount at app/serializers/movement_serializer.rb:15
  #2  ActiveModel::Serializer#read_attribute_for_serialization(attr=:net_amount) ...

# 1ª parada: la respuesta del POST /movements
(rdbg) p [id, amount.to_s, reimbursed_amount.to_s, shared?]
=> [6209, "10000.0", "0.0", true]
(rdbg) p (amount / 2 - reimbursed_amount).to_s
=> "5000.0"
(rdbg) p ((amount - reimbursed_amount) / 2).to_s
=> "5000.0"
(rdbg) c

# 2ª parada: el GET /movements/:id
(rdbg) p [id, amount.to_s, reimbursed_amount.to_s, shared?]
=> [6209, "10000.0", "4000.0", true]
(rdbg) p (amount / 2 - reimbursed_amount).to_s
=> "1000.0"
(rdbg) p ((amount - reimbursed_amount) / 2).to_s
=> "3000.0"
```

- `bt` confirma quién llama a `net_amount` (el serializer), así que lo que se ve es lo que sale en el JSON.
- `p` evalúa expresiones en el contexto del objeto sin tocar el código, y permite probar las dos fórmulas con los mismos datos.
- Otros comandos útiles: `info` (locals e ivars), `n`/`s` (next/step), `up`/`down` (moverse por el stack), `break app/models/expense.rb:32` (agregar un breakpoint sin editar), `c` (continuar).

### 4. La causa

Con `reimbursed_amount = 0` las dos fórmulas coinciden, y por eso los unit specs no lo veían. Con un reintegro, la fórmula vieja descuenta el reintegro **entero** de la mitad del usuario. Pero el reintegro devuelve plata del gasto completo (la cena de 10.000), así que se reparte entre los dos: hay que restar primero y partir después.

### 5. El fix (commit `2679415`)

```ruby
def net_amount
    net = amount - reimbursed_amount
    shared? ? net / 2 : net
end
```

Y el unit spec suma el caso combinado (`shared`, 4.000 → 3.000), para que la próxima vez lo detecte el test más rápido y no solo el flujo.

**Lo que enseña:** el test de integración encontró un bug en una combinación de estados (gasto compartido **y** reintegrado) que surge naturalmente de usar la API en orden. El unit spec, escrito pensando cada caso por separado, no lo había previsto.

## Inspeccionar queries

### `to_sql`

Muestra el SQL de un scope sin ejecutarlo. Sirve en `rails c` o adentro de un `debugger`:

```ruby
user.movements.in_month(Date.new(2026, 11, 1)).of_kind("expense").matching_description("50%_off").to_sql
```

```sql
SELECT "movements".* FROM "movements"
WHERE "movements"."user_id" = 1
  AND "movements"."date" BETWEEN '2026-11-01' AND '2026-11-30'
  AND "movements"."type" = 'Expense'
  AND (movements.description ILIKE '%50\%\_off%')
```

Se ve que los filtros se combinan con `AND` y que los comodines del texto llegan escapados (la sesión 11).

### El log

`log/test.log` tiene cada request con sus queries. Mientras corre un spec:

```bash
tail -f log/test.log
```

En el flujo 2, el `POST /movements/:id/reimbursements` muestra la transacción entera:

```
Processing by ReimbursementsController#create as JSON
  Expense Load   SELECT ... WHERE "movements"."id" = $2 LIMIT $3 FOR UPDATE      # lock en CreateReimbursement
  Expense Load   SELECT ... WHERE "movements"."id" = $2 LIMIT $3 FOR UPDATE      # lock en Income#validate_against_expense
  Income Sum     SELECT SUM((offset_data->>'amount')::numeric) ... offset_data @> '{"target_type":"movement","target_id":6260}'
  Income Create  INSERT INTO "movements" ...
  Income Sum     SELECT SUM(...)                                                 # sync_reimbursed_expenses
  Expense Update UPDATE "movements" SET "reimbursed_amount" = $1 ...
  RELEASE SAVEPOINT
[ActiveJob] Enqueued RecalculateMonthlyStatsJob ...                              # después del commit
```

El log confirma tres cosas que antes solo estaban en el código:

- El lock (`FOR UPDATE`) se toma **dos veces** sobre la misma fila: una en el servicio y otra en la validación del ingreso. Es redundante pero no daña, porque es la misma transacción. Se deja así porque la validación también protege los reintegros que no pasan por el servicio (`PATCH /movements/:id` con `offset_data`).
- El job se encola **después** del `RELEASE SAVEPOINT` (`after_commit`, sesión 9).
- El `GET /movements/:id` hace una sola query del movimiento: `net_amount` se calcula con columnas que ya están cargadas.

### Conteo de queries

Con `count_queries` (`spec/support/query_counter.rb`), `GET /movements?month=2026-11` hace **3 queries** tanto con 2 como con 10 gastos compartidos. Sumar `net_amount` no trajo un N+1 de vuelta.

## Cómo correrlo

```bash
bundle exec rspec spec/integration                # los dos flujos
bundle exec rspec spec/integration/expense_reimbursement_spec.rb:29   # un ejemplo, ideal para un debugger
```
