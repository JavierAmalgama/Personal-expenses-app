# Sesión 11 — Seguridad: SQL injection / XSS + credenciales

Cierra **P10** (ataques básicos: SQL injection, XSS) y **P12** (credenciales, settings, env vars).

## Qué cambia

- `GET /movements?q=texto` es nuevo: busca en la descripción sin distinguir mayúsculas y se combina con `month`, `category_id` y `kind`.
- Los secretos (JWT, Google OAuth) se leen de un solo lugar, `config.x.secrets`. Primero se busca en ENV y después en las credentials encriptadas.
- En producción la app **no arranca** si falta un secreto o `REDIS_URL`, y la base de datos sale de `DATABASE_URL`.

## SQL injection

### 1. La versión vulnerable (commit `0096795`)

```ruby
movements.where("description ILIKE '%#{params[:q]}%'")
```

El texto del usuario se pega dentro del string SQL. Con `q = "') OR 1=1 --"` la query queda así:

```sql
SELECT "movements".* FROM "movements"
WHERE "movements"."user_id" = 1 AND (description ILIKE '%') OR 1=1 --%') ORDER BY "movements"."date" DESC
```

- `')` cierra el string y el paréntesis que agrega Rails.
- `OR 1=1` queda **afuera** del `AND user_id = 1`, así que la condición es verdadera para todas las filas.
- `--` comenta el resto (`%')` y el `ORDER BY`), y la query sigue siendo válida.

El resultado es que la API devuelve **los movimientos de todos los usuarios**. El spec `searching with SQL in the text` lo demuestra: en ese commit falla y la respuesta trae movimientos ajenos.

Que el `@logged_user.movements` aplique el scoping no alcanza: el scoping es solo otra condición dentro del mismo SQL, y la inyección la anula.

### 2. El fix (commit `98e00d2`)

```ruby
scope :matching_description, ->(text) { where("movements.description ILIKE ?", "%#{sanitize_sql_like(text)}%") }
```

- **El placeholder `?`**: Rails cita el valor (`'` → `''`), así que todo el input queda adentro del literal y nunca se interpreta como SQL:
  ```sql
  WHERE "movements"."user_id" = 1 AND (movements.description ILIKE '%'') OR 1=1 --%')
  ```
- **`sanitize_sql_like`**: escapa `%` y `_`. Sin esto no hay inyección, pero `q=%` matchea todo y `q=cuota_3` matchea "cuota 3". No es un agujero de seguridad, pero sí un bug: el usuario busca texto, no patrones.

Las demás formas seguras son el hash (`where(description: x)`), los named binds (`where("x = :v", v: x)`) y Arel. Las que **nunca** hay que usar con input del usuario son la interpolación en `where`/`order`/`select`/`find_by_sql`, y `Arel.sql(params[...])`. Ojo con `order(params[:sort])`: el orden también se inyecta, y se arregla con una lista blanca de columnas.

Revisé las queries que ya existían y todas usan placeholders (`where("expires_at > ?", ...)`, `where("offset_data @> ?", ...)`). El `Arel.sql` de `CategoryTotals` recibe un string fijo, sin input.

### Specs

- `spec/requests/movements_controller_spec.rb`: búsqueda, intento de inyección (responde 200 con `[]`) y comodines literales.
- `spec/models/movement_spec.rb`: el scope, con `%` literal y la comilla escapada en el SQL generado.

## XSS en una API

XSS es cuando un navegador ejecuta como código algo que puso un atacante. Una API JSON no renderiza HTML, pero igual tiene que cuidar dos cosas:

1. **No sanitizar al guardar, escapar al mostrar (output encoding).** La API guarda `<script>…</script>` tal cual y lo devuelve como string JSON. Escapar le toca a quien lo renderiza: React/React Native ya escapan el texto, y el riesgo aparece con `dangerouslySetInnerHTML` o `innerHTML`. Si se sanitizara al guardar, se rompería el dato (alguien puede escribir legítimamente "a < b") y se protegería un solo contexto de salida.
2. **Que el navegador nunca interprete la respuesta como HTML.** Todas las respuestas, incluidos los errores que repiten el input (`InvalidParameterError` devuelve el `kind` recibido), salen con `Content-Type: application/json` y `X-Content-Type-Options: nosniff`. Sin `nosniff`, algunos navegadores "adivinan" el tipo y podrían ejecutar un JSON que se parece a HTML.

Rails ya manda esos headers por defecto (`action_dispatch.default_headers`), así que no hubo que cambiar código. `spec/requests/security_headers_spec.rb` los fija con un test para que un cambio de configuración no los saque sin que nos enteremos.

## Credenciales y settings

### Estrategia

| Qué | Dónde | Por qué |
|---|---|---|
| Secretos (`JWT_SECRET`, `GOOGLE_CLIENT_ID/SECRET`) | ENV **o** `config/credentials/production.yml.enc` | ENV para el host (Docker, Render, etc.); credentials si se prefiere versionarlos encriptados |
| Settings que cambian por ambiente pero no son secretos (`OAUTH_ALLOWED_REDIRECTS`, `REDIS_URL`, `POSTGRES_*`) | ENV | No hace falta encriptarlos, y cambiarlos no requiere un deploy |
| Conexión a la base en producción | `DATABASE_URL` | Una sola variable, que es lo que dan los proveedores |
| Defaults locales | `.env` (gitignored) + `.env.example` (versionado, sin valores) | Cualquiera levanta el proyecto copiando el ejemplo |

`config/initializers/app_secrets.rb` resuelve cada secreto en este orden: **ENV → credentials → default de desarrollo**. En producción no hay default: si falta uno, la app falla al arrancar.

```
$ RAILS_ENV=production SECRET_KEY_BASE=... bin/rails runner 'puts :ok'
app_secrets.rb:9: Missing JWT_SECRET (ENV) or jwt_secret (credentials) (KeyError)
```

Así se evitan dos fallas silenciosas que había antes:

- **JWT firmado con `secret_key_base`.** Funcionaba, pero ataba los tokens a la clave de las cookies: rotar una invalidaba la otra. Ahora en producción la clave de JWT es propia y obligatoria.
- **`database.yml` con `password: 'password'` también en producción.** Ahora los defaults locales viven en un bloque `local` que solo heredan development y test.
- **Redis apuntando a `localhost` en producción.** Sin `REDIS_URL`, Sidekiq y ActionCable arrancaban igual y fallaban recién al encolar. Ahora el arranque de producción falla en `config/initializers/sidekiq.rb`.

### ENV o credentials: el trade-off

- **Credentials** (`bin/rails credentials:edit --environment production`): los secretos quedan versionados y encriptados, y alcanza con una sola variable en el server (`RAILS_PRODUCTION_KEY` o `RAILS_MASTER_KEY`). La desventaja es que hay que custodiar y compartir la key, y cambiar un secreto implica commit y deploy.
- **ENV**: estándar 12-factor, cada plataforma lo maneja en su panel y se rota sin tocar el repo. La desventaja es que los valores no quedan versionados y hay que cargarlos uno por uno en cada ambiente.

El código acepta las dos para no atarse a un proveedor. La elección para este proyecto es **ENV** en el host, y credentials queda disponible como alternativa.

> `config/credentials.yml.enc` viene del template inicial y su `master.key` no está en esta máquina, así que no se puede leer. No se usa: development y test usan `tmp/local_secret.txt` y producción toma `SECRET_KEY_BASE` de ENV. Para usar credentials en producción conviene generar uno por ambiente con `--environment production`, cuya key (`config/credentials/production.key`) quedó agregada al `.gitignore` en esta sesión.

### Verificaciones

- `.gitignore` cubre `/.env*` (salvo `.env.example`) y `/config/master.key`. Faltaba `config/credentials/*.key` y lo agregué.
- Revisé todo el historial de git: nunca se commiteó un `.env`, una `*.key` ni un `*.pem`, y no aparecen patrones de secretos reales (`GOCSPX-`, `AKIA…`, private keys, tokens de GitHub o Slack). Las únicas "passwords" son las de factories y specs.
- `filter_parameter_logging` ya tapa `passw`, `secret`, `token`, `_key` y `code` en los logs, y por coincidencia parcial también `client_secret` y `refresh_token`.
