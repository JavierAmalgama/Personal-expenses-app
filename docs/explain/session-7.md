# Sesión 7 — Auth I: sesiones, tokens, refresh

Cierra **P4** (mantener sesión: expiración de tokens, refresh, cookies vs tokens).

## Antes y después

**Antes:** un token opaco por usuario en `users_tokens`, con `valid_until` opcional (el del seed no vencía nunca). Si alguien lo robaba, tenía acceso para siempre. No había login ni password.

**Después:**

| | Access token | Refresh token |
|---|---|---|
| Formato | JWT firmado (HS256) | 32 bytes aleatorios (opaco) |
| Vida | 15 minutos | 30 días |
| Dónde vive en el server | En ningún lado (stateless) | `refresh_tokens`, **hasheado** (SHA256) |
| Para qué sirve | Cada request (`Authorization: Bearer …`) | Solo para pedir un par nuevo en `POST /session/refresh` |
| ¿Se puede revocar? | No: vence solo | Sí: `revoked_at` |

Endpoints:

- `POST /users`: signup público, con `password` (bcrypt, mínimo 8 caracteres).
- `POST /session`: login. Recibe email y password y devuelve el par de tokens.
- `POST /session/refresh`: recibe el refresh, lo **rota** y devuelve un par nuevo.
- `DELETE /session`: logout. Revoca el refresh que se le pasa. No pide access token: alcanza con tener el refresh. Si lo pidiera, un cliente con el access vencido haría refresh antes del logout (rotando el token) y después revocaría el viejo, dejando vivo el nuevo.
- `GET /me`: el usuario del token. Reemplaza a `GET /users` y `GET /users/:id`, que dejaban ver a cualquier usuario.
- `PATCH /me`: edita nombre, email o contraseña. Cambiar la contraseña pide `current_password` y revoca todos los refresh: si la contraseña se filtró, las sesiones abiertas pueden ser del atacante. Una contraseña actual incorrecta da 422, no 401, porque un 401 haría que el cliente cierre la sesión.
- `GET/POST/PATCH/DELETE /events`: los eventos de cada usuario. Uno ajeno da 404, igual que con los movimientos.

## Cookies vs tokens para esta API

Las dos opciones resuelven lo mismo: que el cliente pruebe quién es en cada request. La diferencia es **quién guarda la credencial y quién la manda**.

**Cookies (`httpOnly`, `secure`, `sameSite`).** El navegador las guarda y las manda solo.
- `httpOnly` impide que JavaScript las lea, así que un XSS no puede robarlas.
- Como el navegador las adjunta automáticamente, aparece **CSRF**: otra página puede disparar un request y la cookie viaja igual. `sameSite=Lax/Strict` lo mitiga, pero un front en otro dominio necesita `SameSite=None; Secure`, CORS con `credentials` y token CSRF.
- Encajan bien con un front web servido desde el mismo dominio que la API.

**Tokens en header (`Authorization: Bearer`).** El cliente guarda el token y lo agrega a mano.
- No hay CSRF: nadie agrega el header por vos.
- El riesgo pasa al almacenamiento. En un navegador, `localStorage` es legible por cualquier script, así que un XSS se lleva el token.
- Funcionan igual en web, nativo y entre dominios.

**Decisión: tokens en header.** El cliente real de esta API es una app **Expo (nativa)**, no un navegador:
- En nativo no hay "cookie jar" del navegador ni `httpOnly`, así que la ventaja principal de las cookies no existe.
- El lugar seguro para guardar secretos es el keychain / keystore (`expo-secure-store`), y eso encaja con un token que el cliente maneja.
- No hay CSRF que mitigar ni CORS con credenciales que configurar.
- Si mañana hay un front web en otro dominio, el mismo esquema sirve. Ese front tendría que cuidarse de XSS (o guardar el refresh en una cookie `httpOnly` aparte, que es la variante híbrida).

## Por qué dos tokens

Un token largo es cómodo pero peligroso si se filtra; uno corto es seguro pero obliga a loguearse cada rato. Separarlos da lo mejor de los dos:

- **El access viaja en cada request**, así que es el que más se expone (logs, proxies, memoria). Dura 15 minutos: si se filtra, sirve poco.
- **El refresh viaja una vez cada 15 minutos** y solo a un endpoint. Por eso puede durar 30 días sin el mismo riesgo.

### El trade-off del JWT (camino A)

Validar un JWT es verificar la firma y el `exp`: **no hay que buscar el token en la base** (sí se carga el usuario por id, una consulta por clave primaria). Eso lo hace barato, pero tiene una contracara: **un access token no se puede revocar**. Después de un logout, el access que ya estaba emitido sigue funcionando hasta que vence. Los 15 minutos son la cota de ese riesgo, y es la razón de que el TTL sea corto.

El refresh sí vive en la base, así que ahí está el control: el logout revoca el refresh, y sin refresh no hay access nuevo.

La alternativa (tokens opacos para los dos) revoca al instante pero pega en la base en **cada** request. Para esta app el costo es chico, pero el camino A muestra los dos mundos.

## Decisiones de seguridad

- **Refresh hasheado.** En la base se guarda `SHA256(token)`, nunca el token. Si se filtra la tabla, no se puede usar contra la API. Alcanza con SHA256 (no bcrypt) porque el token es aleatorio de 256 bits: no hay diccionario que probar.
- **Rotación.** Cada refresh se usa una sola vez: al canjearlo se revoca y se emite otro. Corre en una transacción con `lock!`, así que dos refresh simultáneos con el mismo token no pueden salir bien los dos (el segundo espera y ve el token ya revocado).
- **Detección de reuso.** Si llega un refresh **ya rotado**, alguien más tiene una copia: o es el atacante o es el usuario legítimo después de que el atacante lo usó. No se puede saber cuál, así que se revocan **todos** los refresh del usuario y los dos tienen que volver a loguearse. Esa revocación se hace dentro de la transacción y el error se lanza **afuera**, para que el rollback no la deshaga.
- **Mismo error y mismo tiempo para email inexistente y password mala** (`invalid_credentials`): con un email desconocido igual se corre bcrypt, así ni el mensaje ni la demora revelan qué emails están registrados.
- **El algoritmo está fijado** (`algorithm: "HS256"`). Un token con `alg: none` se rechaza.
- **`expired_token` es un código propio**, distinto de `invalid_token`. Así el front sabe que tiene que hacer refresh en vez de mandar al usuario al login.

## Flujo

```mermaid
sequenceDiagram
    participant App as App (Expo)
    participant API
    participant DB

    App->>API: POST /session {email, password}
    API->>DB: busca user, bcrypt
    API->>DB: INSERT refresh_tokens (digest)
    API-->>App: 201 {access (15m), refresh (30d)}

    App->>API: GET /movements (Bearer access)
    Note over API: verifica firma y exp, carga el user por id
    API-->>App: 200

    Note over App: pasan 15 minutos
    App->>API: GET /movements (Bearer access vencido)
    API-->>App: 401 expired_token

    App->>API: POST /session/refresh {refresh}
    API->>DB: SELECT … FOR UPDATE, revoca el viejo, inserta el nuevo
    API-->>App: 200 {access nuevo, refresh nuevo}
    App->>API: reintenta GET /movements
    API-->>App: 200

    App->>API: DELETE /session {refresh}
    API->>DB: revoked_at = now
    API-->>App: 204
```

## Dónde está el código

- `app/services/access_token.rb`: encode/decode del JWT.
- `app/models/refresh_token.rb`: emisión, hash, `active?`, `revoke!`.
- `app/services/refresh_session.rb`: rotación y detección de reuso.
- `app/controllers/application_controller.rb`: `validate_token` con `Bearer`.
- `app/controllers/sessions_controller.rb`: login, refresh, logout.
- Tests: `spec/requests/sessions_controller_spec.rb` (válido, vencido, refresh, revocado, reuso, logout), `spec/models/refresh_token_spec.rb`, `spec/services/access_token_spec.rb` y el shared example `"requires authorization"` (que corre en todos los endpoints protegidos).
