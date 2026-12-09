OmniAuth.config.test_mode = true

module OmniauthHelpers
    APP_REDIRECT = "finances://auth/callback".freeze

    def google_auth(uid: "google-uid-1", email: "javi@gmail.com", email_verified: true, name: "Javi")
        OmniAuth::AuthHash.new(
            provider: "google_oauth2",
            uid: uid,
            info: { name: name, email: (email if email_verified), unverified_email: email, email_verified: email_verified }
        )
    end

    def mock_google(auth_or_error)
        OmniAuth.config.mock_auth[:google_oauth2] = auth_or_error
    end

    def pkce_pair
        verifier = SecureRandom.urlsafe_base64(48)
        [ verifier, OauthHandoffCode.challenge_for(verifier) ]
    end

    # Returns the query params of the redirect back to the app.
    def google_login(challenge:, app_redirect: APP_REDIRECT)
        get "/auth/google_oauth2", params: { app_redirect: app_redirect, challenge: challenge }.compact
        follow_redirect! if response.redirect? && response.location.include?("/auth/google_oauth2/callback")
        redirect_query
    end

    def redirect_query
        return {} unless response.redirect?

        Rack::Utils.parse_query(URI.parse(response.location).query)
    end
end

RSpec.configure do |config|
    config.include OmniauthHelpers, type: :request
    config.around(:each, type: :request) do |example|
        previous = ENV["OAUTH_ALLOWED_REDIRECTS"]
        ENV["OAUTH_ALLOWED_REDIRECTS"] = "#{OmniauthHelpers::APP_REDIRECT},http://localhost:8083/auth/callback"
        example.run
    ensure
        ENV["OAUTH_ALLOWED_REDIRECTS"] = previous
        OmniAuth.config.mock_auth[:google_oauth2] = nil
    end
end
