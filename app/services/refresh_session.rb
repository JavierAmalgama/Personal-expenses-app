# Rotation: each refresh token works once. Presenting one that was already rotated means someone
# else holds a copy, so every session of that user is revoked.
class RefreshSession
    def self.call(...) = new(...).call

    def initialize(raw_token)
        @raw_token = raw_token
    end

    # nil from the transaction means reuse: raising inside it would roll back the revocation.
    def call
        session = RefreshToken.transaction do
            # The row lock makes two concurrent refreshes with the same token run one after the other.
            token = RefreshToken.lock.find_by_raw(@raw_token)
            raise invalid_refresh_token if token.nil?

            if token.revoked?
                token.user.refresh_tokens.active.update_all(revoked_at: Time.current)
                nil
            else
                raise invalid_refresh_token unless token.active?

                token.revoke!
                IssueSession.call(token.user)
            end
        end

        session || raise(invalid_refresh_token)
    end

    private

    def invalid_refresh_token
        UnauthorizedError.new("Refresh token is invalid, expired or revoked", code: :invalid_refresh_token)
    end
end
