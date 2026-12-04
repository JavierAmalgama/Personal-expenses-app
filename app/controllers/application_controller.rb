class ApplicationController < ActionController::API
    include RenderingHelpers
    include ErrorHandling
    before_action :validate_token

    private

    def validate_token
        token = bearer_token
        raise UnauthorizedError.new("Authorization header is missing", code: :missing_token) if token.blank?

        @logged_user = User.find_by(id: AccessToken.user_id!(token))
        raise UnauthorizedError.new("Token is invalid", code: :invalid_token) if @logged_user.nil?
    end

    def bearer_token
        scheme, token = request.headers["Authorization"].to_s.split(" ", 2)
        token if scheme&.casecmp?("Bearer")
    end
end
