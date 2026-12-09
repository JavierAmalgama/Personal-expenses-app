class OauthController < ApplicationController
    skip_before_action :validate_token

    def callback
        app_redirect = omniauth_params["app_redirect"]
        return render_invalid_app_redirect unless OauthRedirect.allowed?(app_redirect)

        user = SignInWithOauth.call(request.env["omniauth.auth"])
        _, code = OauthHandoffCode.issue!(user, omniauth_params["challenge"])
        redirect_to_app app_redirect, code: code
    rescue ApiError => e
        redirect_to_app app_redirect, error: e.code
    # The browser is on our callback: a JSON error would leave the app waiting for a redirect.
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
        Rails.logger.warn("Google login failed: #{e.class}: #{e.message}")
        redirect_to_app app_redirect, error: "oauth_failed"
    end

    def failure
        app_redirect = omniauth_params["app_redirect"] || params[:app_redirect]
        return render_invalid_app_redirect unless OauthRedirect.allowed?(app_redirect)

        redirect_to_app app_redirect, error: failure_code
    end

    private

    # Callers check app_redirect with OauthRedirect.allowed? first: this allows any host.
    def redirect_to_app(app_redirect, **query)
        redirect_to OauthRedirect.build(app_redirect, **query), allow_other_host: true
    end

    def omniauth_params
        request.env["omniauth.params"] || {}
    end

    def failure_code
        error = request.env["omniauth.error"]
        return error.message if error.is_a?(OmniAuth::AuthenticityError)

        request.env["omniauth.error.type"] || "oauth_failed"
    end

    def render_invalid_app_redirect
        render_error code: :invalid_app_redirect, message: "app_redirect is not an allowed app URI",
            status: :unprocessable_entity
    end
end
