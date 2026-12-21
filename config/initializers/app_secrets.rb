# Loaded before omniauth.rb (initializers run in alphabetical order), which reads these values.
#
# Each secret comes from ENV first (.env locally, the host's settings in production) and otherwise
# from the encrypted credentials of the environment (`bin/rails credentials:edit --environment production`).
# Production refuses to boot without one instead of running on a guessable fallback.
secret = lambda do |env_name, *credentials_path, dev_default: nil|
    value = ENV[env_name].presence || Rails.application.credentials.dig(*credentials_path).presence
    if value.nil? && Rails.env.production?
        raise KeyError, "Missing #{env_name} (ENV) or #{credentials_path.join('.')} (credentials)"
    end

    value || dev_default
end

secrets = Rails.application.config.x.secrets
secrets.jwt = secret.call("JWT_SECRET", :jwt_secret, dev_default: Rails.application.secret_key_base)
secrets.google_client_id = secret.call("GOOGLE_CLIENT_ID", :google, :client_id)
secrets.google_client_secret = secret.call("GOOGLE_CLIENT_SECRET", :google, :client_secret)
