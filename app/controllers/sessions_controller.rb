class SessionsController < ApplicationController
    # Logout is authorized by holding the refresh token: requiring a live access token would let a
    # client whose access expired refresh first and then revoke the old, already rotated token.
    skip_before_action :validate_token

    def create
        user = User.authenticate(params.require(:email), params.require(:password))
        raise UnauthorizedError.new("Email or password is incorrect", code: :invalid_credentials) unless user

        render_response hash: IssueSession.call(user), status: :created
    end

    def google
        user = OauthHandoffCode.redeem!(params.require(:code).to_s, params.require(:code_verifier).to_s)
        render_response hash: IssueSession.call(user), status: :created
    end

    def refresh
        render_successful_response RefreshSession.call(raw_refresh_token)
    end

    def destroy
        RefreshToken.find_by_raw(raw_refresh_token)&.revoke!
        head :no_content
    end

    private

    def raw_refresh_token
        params.require(:refresh_token).to_s
    end
end
