# Sesión 9 — Background jobs (Sidekiq) + trabajos programados

Cierra **P8** (trabajos en segundo plano con Sidekiq) y **P3** (trabajos programados con frecuencia).

## Qué cambia

- Guardar, editar o borrar un movimiento **encola** `RecalculateMonthlyStatsJob`. El request responde sin esperar: los totales del mes se recalculan en otro proceso y quedan en `monthly_stats`.
- `GET /monthly_stats?month=YYYY-MM` devuelve esos totales, uno por moneda. Pueden ir unos segundos atrás del último movimiento guardado (consistencia eventual), y para un dashboard alcanza.
- El 1° de cada mes a las 08:00 (hora de Buenos Aires), sidekiq-cron dispara `ScheduleMonthlySummariesJob`. Ese job encola un `SendMonthlySummaryJob` por cada usuario con presupuesto, y cada uno manda un mail con lo gastado el mes anterior contra el presupuesto.

## Cómo viaja un job

```mermaid
sequenceDiagram
    participant API as Rails (request)
    participant DB as Postgres
    participant R as Redis
    participant S as proceso sidekiq
    API->>DB: COMMIT del movimiento
    API->>R: LPUSH queue:default {job, args}
    API-->>API: responde 201
    S->>R: BRPOP queue:default
    S->>DB: recalcula y hace upsert de monthly_stats
```

- **Redis es solo la cola**, no guarda datos de negocio. El job viaja como JSON, por eso los argumentos son `user_id` y la fecha del mes, nunca un objeto de ActiveRecord: el worker lo vuelve a leer de la base y ve el estado actual.
- **ActiveJob arriba de Sidekiq:** el adapter `:sidekiq` está en `config/application.rb`. Los jobs heredan de `ApplicationJob`, que es la API de Rails: `perform_later`, `retry_on` y `discard_on`, más los matchers de test (`have_enqueued_job`, `perform_enqueued_jobs`). Usar `Sidekiq::Job` directo sería un poco más rápido y daría opciones propias de Sidekiq, pero ata el código a Sidekiq y se testea peor. En test el adapter es `:test`: la cola queda en memoria y no hace falta Redis.

## Qué se fue del request y qué no

| Async (job) | Sync (en el request) |
|---|---|
| Recalcular los totales del mes | Validar y guardar el movimiento |
| Mandar el resumen mensual | El tope del reintegro y su transacción con row lock (sesión 6) |

El criterio: queda en el request lo que el usuario necesita **ver resuelto en la respuesta** o lo que define si la operación es válida. Un reintegro que supera el gasto tiene que fallar con 422 en el momento, no en un job cinco segundos después.

## `after_commit`, no `after_save`

`Movement` encola en `after_commit`. `after_save` corre **dentro** de la transacción, y eso trae dos problemas:

1. El worker puede tomar el job antes del `COMMIT` y leer la base sin el movimiento nuevo. Calcula mal y nadie se entera.
2. Si la transacción termina en rollback (por ejemplo, el reintegro de la sesión 6), el job ya está en Redis y recalcula por algo que nunca pasó.

Los dos casos tienen test (`spec/jobs/recalculate_monthly_stats_job_spec.rb`).

- **Si Redis está caído,** el movimiento ya se commiteó: el error de encolado se loguea y no se propaga. Si llegara como un 500, el cliente reintentaría y duplicaría el movimiento. Los totales de ese mes se ponen al día con su próximo cambio.
- **Un movimiento guardado dos veces en la misma transacción** igual encola sus meses: se juntan en cada `after_save`, porque `after_commit` solo ve los cambios del último guardado. Qué meses se encolan:

- **El mes del movimiento.** Si cambió la fecha, también el mes anterior (`saved_change_to_date`), porque el movimiento salió de ese mes.
- **Al borrar un gasto,** también los meses de sus reintegros: el gasto los borra con `destroy_all` (no con `delete_all`), así cada reintegro corre su propio `after_commit`.
- **No se encola nada** si la edición no puede cambiar los totales (descripción, notas, categoría): solo cuentan fecha, monto, moneda, tipo y `offset_data`.

## Idempotencia: cada job puede correr más de una vez

Sidekiq garantiza **at-least-once**: un job puede ejecutarse dos veces (un retry después de un error que ocurrió tarde, un worker que se cae después de hacer el trabajo pero antes de confirmarlo, o dos encolados por dos ediciones seguidas). Por eso cada job tiene que dejar el mismo resultado aunque corra dos veces.

**`RecalculateMonthlyStatsJob` es idempotente por construcción.**
- `CalculateMonthlyStats` **recalcula desde cero** con un `GROUP BY currency` y hace `upsert_all` sobre el índice único `(user_id, month, currency)`.
- Si sumara deltas (`total += amount`), correrlo dos veces duplicaría el monto. Recalculando, correrlo dos veces da lo mismo (hay test).
- **Recalcular desde cero no alcanza si dos jobs del mismo mes corren a la vez.** Sidekiq tiene 5 hilos, así que puede pasar esto:
  1. El job 1 lee los movimientos.
  2. Se guarda un cambio y se encola el job 2.
  3. El job 2 lee el dato nuevo y escribe primero.
  4. El job 1 escribe después, con lo que había leído antes.

  El último en escribir es el que tiene los datos más viejos, y como no queda otro job pendiente, nadie los corrige. Por eso el service toma un **advisory lock** de Postgres por usuario y mes (`pg_advisory_xact_lock`) antes de leer:
  - Dos recálculos del mismo mes se ejecutan uno después del otro.
  - El que esperó lee después de que el otro terminó, así que ve todo lo commiteado mientras tanto.
  - Los meses distintos no se bloquean entre sí.
  - El lock se libera solo cuando termina la transacción.

  Hay test que lo prueba con dos threads reales, y falla si se saca el lock.

**`SendMonthlySummaryJob` tiene un efecto externo (el mail), así que la idempotencia hay que construirla:**
1. `MonthlySummary.create_or_find_by!(user:, month:)`: el índice único `(user_id, month)` asegura que existe **una sola fila** por usuario y mes, aunque dos copias del job arranquen a la vez.
2. `summary.with_lock` (`SELECT … FOR UPDATE`): si llega una segunda copia, espera a que la primera termine.
3. Si `sent_at` ya está seteado, sale sin hacer nada.
4. Manda el mail con `deliver_now` y recién después setea `sent_at`, todo dentro de la misma transacción.

Si el mail falla, la excepción hace rollback, `sent_at` queda en `nil` y el retry lo vuelve a intentar (hay test).

**El límite honesto:** si el mail sale y justo después se cae la base antes del `COMMIT`, el retry lo manda de nuevo. Cuando hay un efecto fuera de la base, exactly-once no existe: se elige entre "como mucho una vez" (marcar antes de mandar, con riesgo de no mandar nunca) y "al menos una vez" (marcar después). Para un resumen, es preferible algún duplicado raro a que un usuario no reciba nada.

Otro trade-off: se mantiene el lock de la fila mientras se manda el mail. Con un mail por usuario y por mes no importa. Con un proveedor lento y mucho volumen, convendría un estado intermedio (`sending`) en lugar del lock.

**`ScheduleMonthlySummariesJob` no necesita protección propia:** si corre dos veces encola el doble, pero cada `SendMonthlySummaryJob` deduplica.

## Retries

- Una excepción no rescatada vuelve el job a la cola de **retries de Sidekiq**: hasta 25 intentos con backoff exponencial (unos 21 días en total). Después pasa al **Dead set**, visible en `/sidekiq`, desde donde se puede reintentar a mano.
- `retry_on ActiveRecord::Deadlocked` (en `ApplicationJob`): ActiveJob lo reintenta 5 veces con espera, y recién después lo deja subir a Sidekiq.
- `discard_on ActiveRecord::RecordNotFound` / `DeserializationError`: si el usuario se borró entre el encolado y la ejecución, no queda nada para hacer, y reintentar 25 veces solo ensucia la cola.
- **Fan-out:** el job del cron no manda los mails, encola uno por usuario. Si el mail de uno falla, se reintenta solo ese, en lugar de rehacer el lote entero o cortarlo a la mitad. Para encolar se usa `ActiveJob.perform_all_later`, de a 500 usuarios: un solo push a Redis por lote.

## El cron

`config/schedule.yml`:

```yaml
monthly_summary:
  cron: "0 8 1 * * America/Argentina/Buenos_Aires"   # minuto hora día-del-mes mes día-de-semana
  class: "ScheduleMonthlySummariesJob"
```

- El proceso `sidekiq` lo carga solo al arrancar. sidekiq-cron consulta cada 30 segundos qué toca encolar y usa un lock en Redis, así que con varios procesos `sidekiq` el job se encola **una sola vez**. Esa es la ventaja frente a un `crontab` en cada servidor.
- La timezone va en la línea del cron: sin ella, "08:00" sería 08:00 UTC.
- El mes del resumen se calcula **dentro** del job (`Date.current.prev_month`), no se pasa por argumento. Si el 1° de enero se reintenta el 2, sigue pidiendo diciembre.
- **Límite:** si `sidekiq` está caído a esa hora, la ejecución se pierde (sidekiq-cron solo recupera atrasos de hasta 60 segundos). Se puede disparar a mano desde `/sidekiq` → Cron, o con `ScheduleMonthlySummariesJob.perform_later`. Volver a dispararlo es seguro por lo anterior.

## Qué cuenta cada total (`monthly_stats`)

| Columna | Qué es |
|---|---|
| `expenses_total` | Suma de los gastos con fecha en el mes |
| `reimbursed_total` | Suma de `offset_data.amount` de los ingresos con fecha en el mes (reintegros recibidos) |
| `net_spent` | `expenses_total - reimbursed_total`. Es lo que se compara con el presupuesto |
| `income_total` | Ingresos menos su parte de reintegro, porque un reintegro devuelve plata de un gasto, no es plata nueva |

- **Criterio de caja:** el reintegro cuenta en el mes en que entra, no en el del gasto. Si cobrás en noviembre la cena de octubre, baja el neto de noviembre. Hay dos motivos. Uno: los reintegros de un evento o una categoría no tienen un mes de gasto al que atribuirlos. Dos: un reintegro nuevo no reescribe un mes que ya se cerró (y que quizás ya se mandó por mail).
- **Nunca se suman ARS y USD:** hay una fila por moneda, y el resumen compara solo en `budget_currency`.

## Dónde está el código

- `app/jobs/recalculate_monthly_stats_job.rb`, `schedule_monthly_summaries_job.rb`, `send_monthly_summary_job.rb`
- `app/services/calculate_monthly_stats.rb`
- `app/models/movement.rb` (`after_commit`), `app/models/expense.rb` (`destroy_all` de los reintegros)
- `app/mailers/monthly_summary_mailer.rb` + `app/views/monthly_summary_mailer/`
- `config/initializers/sidekiq.rb`, `config/sidekiq.yml`, `config/schedule.yml`, `Procfile.dev`
- Tests: `spec/jobs/`, `spec/services/calculate_monthly_stats_spec.rb`, `spec/requests/monthly_stats_controller_spec.rb`
