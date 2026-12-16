# Sesión 10 — Performance: N+1 queries

Cierra **P2** (resolver N+1 queries).

## Qué cambia

- `GET /movements` devuelve también el evento de cada movimiento (`event: { id, name }`), además del `event_id`. El front ya puede mostrar el nombre sin pedir `/events` aparte.
- `GET /category_totals?month=YYYY-MM` es nuevo: los gastos del mes agrupados por **categoría raíz** y moneda. Los gastos de una subcategoría suman en su padre, y los que no tienen categoría quedan en una fila con `category_id: null`.

## El N+1

Agregar el evento al serializer sin tocar la query es el N+1 de manual. El controller carga los movimientos en una query, y después el serializer pide `object.event` una vez por movimiento:

```
SELECT "movements".* FROM "movements" WHERE "movements"."user_id" = $1 ORDER BY ...
SELECT "events".* FROM "events" WHERE "events"."id" = $1 LIMIT $2   ← uno por movimiento
SELECT "events".* FROM "events" WHERE "events"."id" = $1 LIMIT $2
...
```

### Cómo se detectó

1. **Bullet.** Ya estaba activo en development y test con `Bullet.raise = true`, así que el spec nuevo falló apenas se agregó el campo:

   ```
   Bullet::Notification::UnoptimizedQueryError:
     GET /movements
     USE eager loading detected
       Expense => [:event]
       Add to your query: .includes([:event])
     Call stack
       app/serializers/movement_serializer.rb:19:in `event'
   ```

   El call stack señala la línea exacta del serializer que dispara cada query.

2. **Contando queries.** `spec/support/query_counter.rb` se suscribe a `sql.active_record` y junta cada query del bloque. No cuenta las de schema, las de transacción ni las que sirve el query cache. Es lo mismo que se ve en `log/development.log`, pero se puede usar en un test.

### Antes y después

`GET /movements`, con movimientos que tienen un evento cada uno:

| Movimientos | Antes | Después |
|---|---|---|
| 2 | 5 queries | 4 queries |
| 20 | 23 queries | 4 queries |
| N | 3 + N | 4 |

Las 4 queries de después son el usuario (auth), los movimientos, los eventos (`WHERE id IN (...)`) y las categorías (`WHERE id IN (...)`). Ya no dependen de la cantidad de movimientos.

El fix es una palabra en `MovementsController#filtered_movements`:

```ruby
@logged_user.movements.includes(:event, category: :parent)
```

El spec `runs the same number of queries whatever the number of movements` cuenta las queries del request, agrega movimientos con evento y verifica que el número no cambie. Se probó con el fix revertido y Bullet apagado: espera 6 y obtiene 9, así que el test no depende de Bullet para detectar la regresión.

## `preload`, `eager_load` e `includes`

Medido con 3 movimientos, cada uno con su evento:

| Llamada | Queries | Qué hace |
|---|---|---|
| `preload(:event)` | 2 | `SELECT movements` y después `SELECT events WHERE id IN (...)` |
| `eager_load(:event)` | 1 | Un `LEFT OUTER JOIN events` con todas las columnas renombradas (`t0_r0`, `t0_r1`...) |
| `includes(:event)` | 2 | Rails elige `preload` |
| `includes(:event).where(events: { name: ... })` | 1 | El `where` nombra la tabla `events`, así que Rails pasa a `eager_load` |
| `includes(:event).references(:events)` | 1 | `references` fuerza el JOIN sin necesidad de filtrar |

**Cuándo usar cada una:**

- **`preload`** cuando solo vas a leer la asociación. Son dos queries simples, cada una puede usar su índice, y no repite las columnas del movimiento por cada fila del JOIN.
- **`eager_load`** cuando necesitás filtrar u ordenar por una columna de la asociación, por ejemplo "movimientos del evento que se llama X". `preload` no puede hacerlo, porque la tabla `events` no está en la primera query.
- **`includes`** es el default cómodo. Conviene saber que **cambia de estrategia sola** según lo que haya en el `where`, así que la misma línea puede generar SQL muy distinto.

En `/movements` se usa `includes` y termina siendo `preload`, porque ningún filtro toca `events`. `category: :parent` carga dos niveles: la categoría y, en otra query, los padres de las que son subcategorías.

## Agregar en SQL, no en Ruby

Lo ingenuo para "gastos por categoría" es recorrer los movimientos y sumar en un hash:

```ruby
user.movements.where(type: "Expense").in_month(month).each do |m|
    root = m.category.parent || m.category   # una query por categoría y otra por padre
    totals[[ root.name, m.currency ]] += m.amount
end
```

Tiene dos problemas. Es un N+1 doble (categoría y padre), y además trae **todas las filas** a Ruby para devolver unas pocas. Con un `includes` se arreglan las queries, pero no el segundo problema.

`CategoryTotals` le pide a Postgres solo los totales:

```sql
SELECT roots.id, roots.name, movements.currency, SUM(movements.amount), COUNT(*)
FROM movements
LEFT OUTER JOIN categories ON categories.id = movements.category_id
LEFT JOIN categories roots ON roots.id = COALESCE(categories.parent_id, categories.id)
WHERE movements.user_id = $1 AND movements.type = 'Expense' AND movements.date BETWEEN $3 AND $4
GROUP BY roots.id, roots.name, movements.currency
ORDER BY movements.currency, SUM(movements.amount) DESC, roots.name
```

- `COALESCE(parent_id, id)` resuelve la categoría raíz en SQL. Si la categoría tiene padre, agrupa por el padre; si no, por ella misma.
- Los dos `LEFT JOIN` mantienen los gastos sin categoría: quedan en el grupo `roots.id = NULL`.
- El `WHERE` usa el índice `(user_id, date)` de la sesión 5.

| Gastos en el mes | Loop en Ruby | `GROUP BY` |
|---|---|---|
| 5 | 8 queries | 1 query |
| 50 | 75 queries | 1 query |

El spec del endpoint también fija que el número de queries no crece al agregar gastos.

`CalculateMonthlyStats` (sesión 9) ya seguía este criterio: un solo `GROUP BY currency` con `SUM(...) FILTER (WHERE ...)` para sacar gastos, reintegros e ingresos en la misma pasada.

## Qué no entra

- **Reintegros por categoría.** `/category_totals` suma gastos brutos. Los reintegros pueden apuntar a un gasto, a un evento o a una categoría, y prorratearlos por categoría es otra regla de negocio. El neto del mes sigue en `/monthly_stats`.
- **Paginación de `/movements`.** Con el N+1 resuelto, el costo crece con las filas que se serializan y ya no con las queries. Cuando un usuario tenga miles de movimientos, el próximo paso es paginar.
