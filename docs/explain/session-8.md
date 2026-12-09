# Sesión 8 — Auth II: OAuth2 (Login con Google)

Cierra **P7** (autenticación con OAuth2).

## Qué cambia

Hasta la sesión 7 había una sola forma de conseguir el par de tokens: `POST /session` con email y password. Ahora hay otra: **probar ante Google que sos vos**. Lo que viene después (access de 15 minutos, refresh rotativo, `GET /me`) no cambia. Google solo reemplaza al password como prueba de identidad.

Endpoints nuevos:

- `GET /auth/google_oauth2?app_redirect=…&challenge=…`: arranca el login. Lo atiende el middleware de OmniAuth y redirige a Google.
- `GET /auth/google_oauth2/callback`: adonde vuelve Google. Termina redirigiendo a la app con `?code=…` o `?error=…`.
- `GET /auth/failure`: fallas de OmniAuth (el usuario canceló, `state` no coincide, etc.). También redirige a la app con `?error=…`.
- `POST /session/google {code, code_verifier}`: la app canjea el code por el mismo payload que `POST /session`.

## Los actores de OAuth2

| Rol en OAuth2 | Quién es acá |
|---|---|
| Resource owner | El usuario, dueño de su cuenta de Google |
| Client | **La API Rails**. Tiene el `client_id` y el `client_secret` |
| Authorization server | Google (`accounts.google.com`, `oauth2.googleapis.com`) |
| Resource server | Google (`userinfo`), de donde salen email y nombre |
| User agent | El navegador que abre la app (popup en web, sesión de auth en nativo) |

La app Expo **no** es el client de OAuth: no conoce el secret ni habla con Google. Es un cliente de *nuestra* API.

**Grant:** Authorization Code. Google no le da al navegador ningún token, solo un `code` de un solo uso. La API lo canjea por tokens en una llamada server-to-server que lleva el `client_secret`. Como el secret nunca pasa por el navegador, un code robado de la URL no le sirve a nadie más.

**Scopes:** `openid email profile`. Alcanza para saber quién es (`sub`), su email y si Google lo verificó, y su nombre. No pedimos acceso a Gmail, Drive ni nada más.

## Flujo

```mermaid
sequenceDiagram
    participant App as App (Expo)
    participant Nav as Navegador
    participant API
    participant Google
    participant DB

    Note over App: verifier aleatorio<br/>challenge = base64url(SHA256(verifier))
    App->>Nav: abre /auth/google_oauth2?app_redirect=…&challenge=…
    Nav->>API: GET /auth/google_oauth2
    Note over API: valida app_redirect (lista blanca) y challenge<br/>guarda state + params en la cookie de sesión
    API-->>Nav: 302 a Google (client_id, scope, state, redirect_uri = callback de la API)
    Nav->>Google: el usuario elige la cuenta y acepta
    Google-->>Nav: 302 a /auth/google_oauth2/callback?code=…&state=…
    Nav->>API: GET callback
    Note over API: compara state con la cookie (anti-CSRF)
    API->>Google: POST /token (code + client_secret)
    Google-->>API: access_token + id_token
    API->>Google: GET userinfo
    Google-->>API: sub, email, email_verified, name
    API->>DB: find-or-create User + Identity
    API->>DB: INSERT oauth_handoff_codes (digest, challenge, 60s)
    API-->>Nav: 302 a app_redirect?code=HANDOFF
    Nav-->>App: la app recibe la URL
    App->>API: POST /session/google {code, code_verifier}
    Note over API: SHA256(verifier) == challenge, marca el code usado
    API-->>App: 201 {access, refresh, user}
```

## Paso a paso

1. **La app arranca el login.** Genera un `code_verifier` aleatorio que se queda en memoria, calcula su `challenge` y abre el navegador en la API. Le dice adónde volver (`app_redirect`).
2. **La API valida y redirige.** `app_redirect` tiene que estar en `OAUTH_ALLOWED_REDIRECTS`. Si no lo está, responde 422 sin redirigir, porque redirigir a cualquier URL sería un *open redirect* que le entrega el code a otro sitio. OmniAuth genera un `state` aleatorio, lo guarda en la cookie de sesión y manda al usuario a Google.
3. **Google autentica.** El usuario elige su cuenta y acepta los scopes. Google vuelve al `redirect_uri` registrado en Google Cloud, que es el callback de la API, con `code` y `state`.
4. **La API comprueba `state`.** Si no coincide con el de la cookie, alguien está intentando meter en tu navegador un login que no empezaste (CSRF) y la respuesta es `csrf_detected`.
5. **La API canjea el code.** Lo hace server-to-server con el `client_secret`, recibe los tokens de Google y lee el perfil. Los tokens de Google se descartan: no los necesitamos.
6. **Mapeo de identidad** (`SignInWithOauth`), en este orden:
   1. Si ya hay una `Identity` con ese `(provider, uid)`, se usa su user. El `uid` es el `sub` de Google, que no cambia aunque el usuario cambie de email.
   2. Si no, Google tiene que haber verificado el email (ver abajo); si no lo verificó, `email_not_verified`.
   3. Si hay un `User` con ese email, se le vincula la identidad. Si no hay, se crea un `User` sin password y su `Identity`.
7. **Handoff a la app.** La API no pone tokens en la URL, porque las URLs quedan en historiales, logs y deep links que otras apps pueden interceptar. Emite un code propio de un solo uso, válido 60 segundos, guardado hasheado y **atado al challenge**, y redirige a `app_redirect?code=…`.
8. **Canje final.** La app manda el code junto con el `verifier`. La API verifica que `SHA256(verifier)` sea igual al challenge, marca el code como usado y responde con `IssueSession`, lo mismo que un login con password.

## Por qué el challenge (PKCE en nuestro tramo)

El inicio del login es un `GET`, porque el navegador que abre la app no puede hacer un `POST` con token. OmniAuth avisa que eso habilita *login CSRF* (CVE-2015-9284): un atacante podría hacer que tu navegador termine logueado en **su** cuenta. Y en nativo, otra app podría registrar el mismo scheme y quedarse con el deep link.

El challenge resuelve los dos casos. El code solo se canjea con el `verifier`, y el verifier existe únicamente en la memoria de la app que arrancó el login:

- Un login que empezó el atacante termina en un code que solo el verifier del atacante canjea. Tu app no tiene ese verifier.
- Un deep link interceptado trae un code que la app intrusa no puede canjear.

Un verifier equivocado **también quema el code**: si llegó un verifier que no corresponde, el code ya está en manos de otro.

## Vincular cuentas: por qué importa `email_verified`

Si Javi ya tiene cuenta con `javi@gmail.com` + password y entra por primera vez con Google:

- **Google dice `email_verified: true`:** se agrega la `Identity` al mismo user. No se duplica la cuenta, sus datos siguen ahí y el password sigue funcionando.
- **No verificado:** se rechaza con `email_not_verified` y la app le pide entrar con password. Sin este control, cualquiera podría poner `javi@gmail.com` como email (sin verificar) en su cuenta de Google y entrar a la Libreta de Javi.

Un email sin verificar también se rechaza cuando **no** hay cuenta. Si se creara, el que lo puso primero tendría una cuenta con el email de Javi; cuando Javi entrara después con su Google verificado, quedaría vinculado a esa misma cuenta, que el otro sigue usando.

Los usuarios creados por Google no tienen password (`password_digest` nulo). `User.authenticate` igual corre bcrypt para ellos, para que el tiempo de respuesta no revele qué cuentas existen. Pueden ponerse una con `PATCH /me` sin mandar `current_password`: no tienen una actual, y el access token ya prueba quiénes son.

## Errores

| Situación | Resultado |
|---|---|
| `app_redirect` fuera de la lista blanca | `422 invalid_app_redirect`, sin redirigir |
| Falta el `challenge` | `app_redirect?error=missing_challenge` |
| El usuario cancela en Google | `app_redirect?error=access_denied` |
| `state` no coincide | `app_redirect?error=csrf_detected` |
| Google rechaza el code | `app_redirect?error=invalid_credentials` |
| Email sin verificar (sin identidad vinculada) | `app_redirect?error=email_not_verified` |
| No se pudo guardar el user o la identidad (ya tiene otra cuenta de Google, logins simultáneos) | `app_redirect?error=oauth_failed` |
| Code vencido, usado o con verifier incorrecto | `401 invalid_oauth_code` en `POST /session/google` |

## Detalles que mordieron

- **`redirect_uri` es una palabra reservada.** La gema de Google le reenvía a Google cualquier parámetro `redirect_uri` del pedido como si fuera el suyo. Con ese nombre, Google habría mandado el code directo a la app y salteado la API (y respondido `redirect_uri_mismatch`). Por eso el parámetro se llama `app_redirect`. Los specs no lo detectan, porque el modo test de OmniAuth no habla con Google.
- **API-only no tiene sesión.** OmniAuth necesita guardar `state` entre el redirect a Google y el callback. Se agregaron `ActionDispatch::Cookies` y una cookie de sesión de 10 minutos (`config/application.rb`), que solo usa este flujo.
- **`json` fijado en 2.x.** `oauth2` trae `faraday`, que resolvía `json 3`. Esa versión eliminó `quirks_mode`, que Rails 7.1 todavía usa, y rompía todos los campos `jsonb`.

## Dónde está el código

- `config/initializers/omniauth.rb`: proveedor, scopes, GET permitido, validación del pedido y `on_failure`.
- `app/services/oauth_redirect.rb`: lista blanca de `app_redirect`.
- `app/controllers/oauth_controller.rb`: callback y failure.
- `app/services/sign_in_with_oauth.rb`: find, link o create del user.
- `app/models/identity.rb` y `app/models/oauth_handoff_code.rb`.
- `app/controllers/sessions_controller.rb#google`: canje final.
- Front: `finances-front/src/api/googleLogin.ts`, `src/app/auth/callback.tsx` y el botón en `src/app/login.tsx`.
- Tests: `spec/requests/oauth_controller_spec.rb` (el flujo completo con el modo test de OmniAuth), `spec/services/sign_in_with_oauth_spec.rb`, `spec/models/oauth_handoff_code_spec.rb` (incluye el vector de PKCE del RFC 7636) y `POST /session/google` en `spec/requests/sessions_controller_spec.rb`.

## Configuración

Google Cloud: un OAuth client de tipo **Web application** con redirect URI `http://localhost:3001/auth/google_oauth2/callback`, y la pantalla de consentimiento en modo *Testing* con tu mail como test user. Variables en `.env` (ver `.env.example`): `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `OAUTH_ALLOWED_REDIRECTS`.
