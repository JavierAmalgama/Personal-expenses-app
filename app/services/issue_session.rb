class IssueSession
    def self.call(...) = new(...).call

    def initialize(user)
        @user = user
    end

    def call
        refresh_token, raw_refresh_token = RefreshToken.issue!(@user)
        access_token, access_token_expires_at = AccessToken.encode(@user)

        {
            access_token: access_token,
            access_token_expires_at: access_token_expires_at.iso8601,
            refresh_token: raw_refresh_token,
            refresh_token_expires_at: refresh_token.expires_at.iso8601,
            user: @user.serialize
        }
    end
end
