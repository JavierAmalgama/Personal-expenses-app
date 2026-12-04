# Only the SHA256 of the token is stored: a leaked table can't be replayed against the API.
class RefreshToken < ApplicationRecord
    TTL = 30.days

    belongs_to :user

    validates :token_digest, presence: true, uniqueness: true
    validates :expires_at, presence: true

    scope :active, -> { where(revoked_at: nil).where("expires_at > ?", Time.current) }

    def self.issue!(user)
        raw_token = SecureRandom.urlsafe_base64(32)
        record = create!(user: user, token_digest: digest(raw_token), expires_at: TTL.from_now)
        [ record, raw_token ]
    end

    def self.find_by_raw(raw_token)
        find_by(token_digest: digest(raw_token))
    end

    def self.digest(raw_token)
        Digest::SHA256.hexdigest(raw_token)
    end

    def active?
        !revoked? && expires_at.future?
    end

    def revoked?
        revoked_at.present?
    end

    def revoke!
        update!(revoked_at: Time.current) unless revoked?
    end
end
