# finances-back

API Rails 7.1 (modo API) + PostgreSQL para una herramienta de seguimiento de gastos personales.
Es el punto de partida de la capacitación de backend: trae la infraestructura armada
(autenticación, helpers de render, manejo de errores, RSpec + rswag + FactoryBot)
y solo los modelos `User` y `RefreshToken`. El dominio de finanzas se construye siguiendo
[ROADMAP.md](ROADMAP.md).

## Requisitos

- Ruby 3.1.4 (`rbenv`)
- PostgreSQL
- Redis, para Sidekiq (`brew install redis && brew services start redis`)

## Setup

```bash
eval "$(rbenv init - zsh)"
bundle install
cp .env.example .env          # completar con las credenciales de tu Postgres y de Google
bin/rails db:prepare db:seed
```

El seed crea el usuario `demo@finances.test` con la password `demo-password-123`
(configurable con `DEMO_PASSWORD`). Para usar la API, primero hacé login con `POST /session`.

## Correr

```bash
bin/rails server -b 0.0.0.0 -p 3001   # 3001: el callback de Google apunta ahí. 0.0.0.0 para emulador y celulares
```

- `GET /up` — health check (sin token)
- `GET /api-docs` — Swagger UI
- `POST /session` (login), `POST /session/refresh`, `POST /session/google`, `GET /auth/*`
  (login con Google) y `POST /users` (signup) son públicos.
- El resto exige `Authorization: Bearer <access_token>`. Sin header → `401 missing_token`,
  token inválido → `401 invalid_token`, vencido → `401 expired_token` (el cliente hace refresh).
- Access token: JWT de 15 minutos. Refresh token: 30 días, se rota en cada uso.
  Detalle y justificación en [`docs/explain/session-7.md`](docs/explain/session-7.md).
- `JWT_SECRET` firma los access tokens (si falta, usa `secret_key_base`).

### Jobs (Sidekiq)

Los jobs corren en un proceso aparte que lee de Redis. Sin ese proceso, los jobs se acumulan en la cola
y no se ejecutan.

```bash
bundle exec sidekiq -C config/sidekiq.yml
```

`Procfile.dev` levanta los dos procesos juntos (`foreman start -f Procfile.dev`).

- `RecalculateMonthlyStatsJob`: se encola al guardar o borrar un movimiento y alimenta `GET /monthly_stats?month=`.
- `ScheduleMonthlySummariesJob`: cron del 1° de cada mes a las 08:00 de Buenos Aires (`config/schedule.yml`).
  Manda el resumen del mes anterior contra el presupuesto. En development los mails se escriben en `tmp/mails/`.
- `GET /sidekiq` (solo en development y desde esta compu): colas, retries, dead set y jobs del cron.
- El deploy de producción no levanta un proceso `sidekiq` ni define `REDIS_URL`: sin los dos, los jobs no corren.

Idempotencia, retries y por qué `after_commit`: [`docs/explain/session-9.md`](docs/explain/session-9.md).

CORS permite cualquier puerto de `localhost` (`config/initializers/cors.rb`) para el front web.

## Login con Google (OAuth2)

La API es el *client* de OAuth2 (grant Authorization Code, scopes `openid email profile`): hace el
redirect a Google, recibe el `code` y lo canjea server-to-server con el `client_secret`. La app
nunca habla con Google ni recibe tokens en una URL: recibe un code propio de un solo uso, atado a un
challenge PKCE, y lo canjea en `POST /session/google` por los mismos tokens que el login con password.

```mermaid
sequenceDiagram
    participant App as App (Expo)
    participant API
    participant Google

    App->>API: GET /auth/google_oauth2?app_redirect=…&challenge=…
    API-->>App: 302 a Google (client_id, scope, state)
    App->>Google: el usuario elige la cuenta y acepta
    Google-->>API: GET /auth/google_oauth2/callback?code=…&state=…
    API->>Google: canjea el code con el client_secret y lee el perfil
    Note over API: valida state, find / link / create del User
    API-->>App: 302 a app_redirect?code=HANDOFF (60 s, un solo uso)
    App->>API: POST /session/google {code, code_verifier}
    API-->>App: 201 {access, refresh, user}
```

- **Identidad:** se busca por `(provider, uid)` en `identities`. Si no está, Google tiene que haber
  verificado el email (`email_verified`); si no, `email_not_verified`. Con un user con ese email se
  vincula; si no hay, se crea sin password (puede ponerse una con `PATCH /me` sin `current_password`).
- **Errores:** vuelven a la app como `?error=` (`access_denied`, `csrf_detected`,
  `email_not_verified`, `missing_challenge`, `oauth_failed`); un `app_redirect` fuera de la lista blanca es `422`; un
  code vencido, usado o con verifier incorrecto es `401 invalid_oauth_code`.
- **Configuración:** OAuth client "Web application" en Google Cloud con redirect URI
  `http://localhost:3001/auth/google_oauth2/callback`; `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` y
  `OAUTH_ALLOWED_REDIRECTS` en `.env` (ver `.env.example`).

Paso a paso, decisiones de seguridad y detalles en [`docs/explain/session-8.md`](docs/explain/session-8.md).

## Seguridad

Secretos: `JWT_SECRET`, `GOOGLE_CLIENT_ID` y `GOOGLE_CLIENT_SECRET` se leen de ENV o de las credentials
encriptadas (`bin/rails credentials:edit --environment production`). Producción no arranca si falta alguno, ni sin `REDIS_URL`.
La base de producción sale de `DATABASE_URL`.

Checklist para cada cambio:

- [ ] **SQL:** nunca interpolar input en `where`, `order`, `select` ni `find_by_sql`. Usar hash, `?` o
      `:named` binds; `sanitize_sql_like` para búsquedas con `LIKE`, y una lista blanca de columnas para `order`.
- [ ] **Scoping:** todo lo del usuario se busca desde `@logged_user` (`@logged_user.movements.find`), y lo ajeno da `404`.
- [ ] **Strong params:** solo `params.permit(...)` con los campos esperados.
- [ ] **XSS:** la API devuelve el texto tal cual y siempre como JSON (`nosniff`). Escapar le toca al cliente al
      renderizar (nada de `dangerouslySetInnerHTML` con datos del usuario).
- [ ] **Errores:** un `500` no devuelve el mensaje ni el stacktrace.
- [ ] **Secretos:** nada de claves en el código ni en commits. Van en `.env` (gitignored) o en credentials, y
      un placeholder vacío en `.env.example`. Un secreto commiteado se **rota**; borrarlo del repo no alcanza.
- [ ] **Logs:** parámetros sensibles en `filter_parameter_logging`.
- [ ] **Redirects:** solo a URIs de la lista blanca (`OAUTH_ALLOWED_REDIRECTS`).

Reproducción del SQL injection, el fix, XSS en una API y la estrategia de credenciales en
[`docs/explain/session-11.md`](docs/explain/session-11.md).

## Datos de volumen

```bash
bin/rails "perf:seed_movements[200000]"   # solo development: 20 usuarios perf-N@finances.test + reintegros
```

Sirve para que `EXPLAIN ANALYZE` muestre planes reales. Con pocas filas Postgres siempre hace Seq Scan.

## Tests y documentación

```bash
bundle exec rspec
bin/rails rswag:specs:swaggerize   # regenera swagger/v1/swagger.json desde los specs de requests
bundle exec rspec spec/integration # flujos completos: signup → listado del mes, gasto → reintegro → neto
```

Los specs de `spec/integration` recorren la API solo por HTTP, como un cliente. Unit vs request vs integración,
el bug del neto debuggeado paso a paso con `debug` y cómo inspeccionar queries en
[`docs/explain/session-12.md`](docs/explain/session-12.md).

## Estructura y convenciones

```
app/controllers/application_controller.rb    validate_token + rescue_from de errores comunes
app/controllers/concerns/rendering_helpers.rb render_object / render_collection / render_error
app/models/application_record.rb             #serialize (ActiveModelSerializers)
app/serializers/                             un serializer por modelo
swagger/definitions/                         schema de cada modelo para rswag (<modelo>_definition)
spec/requests/                               specs de rswag: documentan y testean cada endpoint
spec/shared_contexts|shared_examples/        "with valid token", "requires authorization"
spec/support/requests.rb                     send_request, expect_object_response, schemas
```

Para cada recurso nuevo: migración → modelo + validaciones → factory + spec de modelo →
serializer + spec → swagger definition → controller + ruta → spec de request.

Errores: `RecordInvalid` → `422 invalid_record`, `RecordNotFound` → `404 record_not_found`,
`ArgumentError` → `422 invalid_argument`, con el formato
`{ "response": { "error_name": ..., "error_message": ... } }`.

## Modelo de datos

```mermaid
erDiagram
    users ||--o{ refresh_tokens : "mantiene sesión con"
    users ||--o{ identities : "entra con"
    users ||--o{ oauth_handoff_codes : "termina login con"
    users ||--o{ movements : registra
    users ||--o{ categories : define
    users ||--o{ events : organiza
    users ||--o| user_settings : configura
    categories ||--o{ categories : "subcategorías (parent_id)"
    categories ||--o{ movements : clasifica
    events ||--o{ movements : agrupa

    users {
        bigint id PK
        string name
        string email UK
        string password_digest "null si solo entra con Google"
    }
    identities {
        bigint id PK
        bigint user_id FK "único por (user_id, provider)"
        string provider "google_oauth2"
        string uid "sub de Google, único por provider"
        string email
    }
    oauth_handoff_codes {
        bigint id PK
        bigint user_id FK
        string token_digest UK
        string challenge "PKCE S256"
        datetime expires_at
        datetime used_at
    }
    refresh_tokens {
        bigint id PK
        bigint user_id FK
        string token_digest UK
        datetime expires_at
        datetime revoked_at
    }
    categories {
        bigint id PK
        bigint user_id FK
        bigint parent_id FK "null = categoría raíz"
        string name "único por (user_id, parent_id)"
        movement_kind kind "enum: income | expense"
    }
    events {
        bigint id PK
        bigint user_id FK
        string name
    }
    movements {
        bigint id PK
        bigint user_id FK
        bigint category_id FK "nullable"
        bigint event_id FK "nullable"
        movement_kind kind "enum: income | expense"
        date date
        string description
        decimal amount "12,2"
        currency currency "enum: ARS | USD"
        payment_method payment_method "enum, nullable"
        credit_card_brand credit_card "enum, nullable"
        string beneficiary
        text notes
        boolean shared
        jsonb offset_data "reintegro, solo en income"
    }
    user_settings {
        bigint id PK
        bigint user_id FK,UK
        decimal monthly_budget "12,2"
        currency budget_currency "enum: ARS | USD"
    }
```

### Normalización: de dónde venimos

La primera versión de `movements` guardaba la categoría como texto:

| id | user_id | description | category | subcategory |
|----|---------|-------------|----------|-------------|
| 2 | 1 | Alquiler octubre | Vivienda | Alquiler |
| 5 | 1 | Expensas | Vivienda | Expensas |
| 6 | 1 | Alquiler noviembre | vivienda | Alquiler |

- **1FN** (valores atómicos, sin grupos repetidos): se cumplía, porque cada celda tiene un solo valor.
- **2FN** (cada columna depende de toda la clave): se cumplía, porque la clave es `id`, simple.
- **3FN** (sin dependencias transitivas): **no se cumplía**. Que "Alquiler" sea hija de "Vivienda" y que sea un gasto son hechos de la *categoría*, no del movimiento, pero se repetían en cada fila. Eso provoca anomalías:
  - **De actualización:** renombrar "Vivienda" obliga a tocar todos los movimientos, y si se escapa uno quedan dos categorías.
  - **De inserción:** no se puede crear una categoría sin tener un movimiento.
  - **De consistencia:** "Vivienda" y "vivienda" pasan a ser categorías distintas.

Ahora la categoría es una entidad (`categories`) y el movimiento solo guarda `category_id`.

### Decisiones

- **`categories` en tabla propia, por usuario y con `parent_id`.** La taxonomía es configurable por cada usuario, así que la tabla lleva `user_id`. Las subcategorías se resuelven con autorreferencia, con un solo nivel validado en el modelo. El índice único `(user_id, parent_id, name)` con `NULLS NOT DISTINCT` hace que Postgres tampoco acepte dos categorías raíz con el mismo nombre. El movimiento apunta a la categoría más específica (la subcategoría si la tiene) y la raíz se deriva por `parent`. Así se evita guardar `category_id` y `subcategory_id` juntos y que contradigan. Las "categorías aprendidas" del front son simplemente estas filas.
- **`kind` en la categoría y en el movimiento.** Puede parecer duplicado, pero cumplen roles distintos: el del movimiento define el signo del monto y el de la categoría define en qué listas aparece. El modelo valida que coincidan.
- **`events` como tabla.** Un viaje o un cumpleaños tiene identidad propia (nombre, y a futuro fechas o participantes) y agrupa muchos movimientos. Es una relación 1:N opcional, y si se borra el evento el `event_id` queda en `NULL` (`on_delete: :nullify`).
- **`user_settings` 1:1 en vez de columnas en `users`.** Separa la identidad (users) de las preferencias, y las columnas quedan tipadas y validables. La unicidad de `user_id` garantiza el 1:1 en la base.
- **`payment_method` y `credit_card` como listas fijas, no tablas.** No cambian por usuario, así que no ganan nada siendo una tabla. Desde la sesión 5 son enums de Postgres (ver abajo).
- **FKs con `on_delete`.** `cascade` para lo que pertenece al usuario y `nullify` para referencias opcionales (categoría y evento del movimiento). La base mantiene la integridad aunque se borre por fuera de Rails.

### Migraciones reversibles

Todas se pueden revertir con `bin/rails db:rollback`:

| Migración | Cómo revierte |
|-----------|---------------|
| `CreateCategories`, `AddCategoryToMovements`, `CreateEvents`, `CreateUserSettings` | `change`: Rails infiere la inversa (`drop_table`, `remove_reference`). |
| `MoveMovementCategoriesToTable` | `up`/`down` explícitos. Es una migración de datos en SQL que Rails no puede invertir solo: `up` crea las categorías a partir de los strings y llena `category_id`, y `down` reconstruye los strings desde el join. |
| `RemoveCategoryStringsFromMovements` | `change`, pasando el tipo en `remove_column` y las columnas en `remove_index` para que Rails sepa recrearlas. |

Verificado con datos: `db:rollback STEP=6` deja los strings de categoría idénticos a los originales, y volver a migrar reproduce el mismo `schema.rb`. La única diferencia después del rollback es el **orden** de las columnas `category`/`subcategory`, porque Postgres las agrega al final de la tabla. No cambia nada funcional.

## Índices y tipos SQL

Medido con 220.009 movimientos (`perf:seed_movements[200000]`, ~11.000 por usuario). Los planes completos y cómo reproducirlos están en [`docs/explain/session-5.md`](docs/explain/session-5.md).

### Índices de `movements`

| Índice | Por qué |
|--------|---------|
| `(user_id, date)` | Lo usan todas las pantallas: "movimientos del usuario en un mes" y "últimos N del usuario". Filtro por mes: **2,2 ms vs 17,4 ms** sin índice (270 páginas leídas vs 3.430). Últimos 50: **0,05 ms vs 11,3 ms**, porque recorre el índice hacia atrás y corta en 50 sin ordenar toda la tabla. |
| `category_id`, `event_id` | FKs: aceleran el filtro por categoría y los `ON DELETE SET NULL` cuando se borra una categoría o un evento (sin índice, cada borrado recorre toda la tabla). |
| `offset_data` (GIN, `jsonb_path_ops`) | Buscar los reintegros de un gasto con `@>`: **1,9 ms vs 6,0 ms**. `jsonb_path_ops` solo soporta `@>`, pero es más chico y rápido que el operator class por defecto, y es el único operador que usamos. |

**Lo que se sacó o no se creó:**
- **`(user_id)` solo: eliminado.** Es redundante con `(user_id, date)`, porque Postgres usa la primera columna de un índice compuesto como si fuera un índice propio. Medido: con solo `(user_id)`, "últimos 50" tarda 3,0 ms (lee y ordena los ~11.000 movimientos del usuario) contra 0,05 ms con el compuesto. Mantenerlo solo agrega costo en cada INSERT/UPDATE y espacio en disco.
- **`kind`, `shared`, `currency`: sin índice.** Baja cardinalidad: `kind = 'expense'` matchea el 85% de las filas. Con un índice en `kind` creado a propósito, el planner lo ignora y hace Seq Scan igual, porque leer casi toda la tabla por índice es más caro que leerla de corrido.

**Regla:** un índice paga cuando la consulta es frecuente y el filtro es selectivo (devuelve pocas filas sobre muchas). Cada índice extra cuesta en escrituras, y esta tabla se escribe en cada movimiento.

### Enums de Postgres

`kind` (movements y categories), `currency` (movements y user_settings), `payment_method` y `credit_card` pasaron de `string` a tipos enum nativos (`movement_kind`, `currency`, `payment_method`, `credit_card_brand`). Antes solo validaba Rails, y un `update_column`, un SQL a mano o un `insert_all` podían guardar `kind = 'gift'`. Ahora la base responde `invalid input value for enum` (hay test).

- **Enum de Postgres vs `CHECK`:** el enum es un tipo con nombre que se reutiliza (`currency` lo comparten dos tablas) y ocupa 4 bytes. Su contra: agregar un valor es fácil (`ALTER TYPE ... ADD VALUE`, o `add_enum_value` en Rails 7.1+), pero quitarlo o renombrarlo obliga a recrear el tipo. Para listas cerradas que casi no cambian, como estas, el trade-off conviene.
- **Rails sigue declarando el `enum`** (o el `inclusion` de `currency`): da los mensajes de validación y los helpers (`income?`, `payment_method_credit_card?`), mientras la base es la última barrera.
- **La migración tiene `up`/`down` explícitos:** cambiar el tipo de una columna con datos (`USING kind::movement_kind`) no es algo que Rails pueda invertir solo. El default `'ARS'` se saca y se repone alrededor del cambio de tipo, porque Postgres no castea el default automáticamente.

### `offset_data` (jsonb)

Un movimiento `income` puede ser el reintegro de un gasto, de un evento o de una categoría de gastos:

```json
{ "target_type": "movement", "target_id": 12, "amount": "5000.00" }
```

- **Por qué jsonb:** el reintegro apunta a tres tipos de destino distintos, y a futuro puede sumar datos que varían (banco, porcentaje, tope). Con columnas haría falta una FK nullable por cada destino.
- **El costo:** `target_id` no es una FK real. Si se borra el gasto, el reintegro queda apuntando a un id que no existe, y la base no lo impide. Lo cubre el modelo: valida la forma, que solo vaya en `income`, que el monto no supere el del movimiento y que el destino sea un gasto del mismo usuario.
- **Cómo se consulta:** `Movement.offsetting("movement", id)` usa `@>` (servido por el índice GIN) y `Movement.offset_total` suma con `(offset_data->>'amount')::numeric`.
- La creación transaccional del reintegro (guardar el ingreso y actualizar el gasto) queda para la sesión 6.
