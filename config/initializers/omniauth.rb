# The app opens /auth/google_oauth2 in a browser, which can only GET. OmniAuth defaults to POST
# plus a form token against login CSRF; here the PKCE challenge covers it instead: a login started
# by someone else ends in a code that only their verifier redeems.
OmniAuth.config.allowed_request_methods = %i[get]
OmniAuth.config.silence_get_warning = true
# Our param is `app_redirect`, not `redirect_uri`: the Google strategy forwards a `redirect_uri`
# request param to Google as its own, which would send the code past the API.
OmniAuth.config.request_validation_phase = lambda do |env|
    params = Rack::Request.new(env).params
    raise OmniAuth::AuthenticityError, "invalid_app_redirect" unless OauthRedirect.allowed?(params["app_redirect"])
    raise OmniAuth::AuthenticityError, "missing_challenge" if params["challenge"].blank?
end
OmniAuth.config.on_failure = ->(env) { OauthController.action(:failure).call(env) }
OmniAuth.config.logger = Rails.logger

Rails.application.config.middleware.use OmniAuth::Builder do
    secrets = Rails.application.config.x.secrets
    provider :google_oauth2, secrets.google_client_id, secrets.google_client_secret,
        scope: "openid,email,profile", prompt: "select_account"
end
