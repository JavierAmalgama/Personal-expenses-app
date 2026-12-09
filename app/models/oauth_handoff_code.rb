# Bound to the PKCE challenge of the app that started the login: a code caught from the redirect
# is useless without the verifier only that app holds.
class OauthHandoffCode < ApplicationRecord
    include DigestedToken

    TTL = 60.seconds

    belongs_to :user

    validates :challenge, presence: true
    validates :expires_at, presence: true

    def self.issue!(user, challenge)
        raw_code = generate_raw_token
        record = create!(user: user, challenge: challenge, token_digest: digest(raw_code), expires_at: TTL.from_now)
        [ record, raw_code ]
    end

    # Spent on the first attempt, right verifier or not: a wrong one means the code reached someone else.
    def self.redeem!(raw_code, verifier)
        transaction do
            record = lock.find_by_raw(raw_code)
            raise invalid_code if record.nil? || record.used_at.present? || record.expires_at.past?

            record.update!(used_at: Time.current)
            record.matches?(verifier) ? record.user : nil
        end || raise(invalid_code)
    end

    # PKCE S256: base64url(SHA256(verifier)) without padding.
    def self.challenge_for(verifier)
        Base64.urlsafe_encode64(Digest::SHA256.digest(verifier.to_s), padding: false)
    end

    def self.invalid_code
        UnauthorizedError.new("OAuth code is invalid, expired or already used", code: :invalid_oauth_code)
    end

    def matches?(verifier)
        ActiveSupport::SecurityUtils.secure_compare(self.class.challenge_for(verifier), challenge)
    end
end
