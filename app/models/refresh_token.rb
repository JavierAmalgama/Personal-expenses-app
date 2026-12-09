class RefreshToken < ApplicationRecord
    include DigestedToken

    TTL = 30.days

    belongs_to :user

    validates :expires_at, presence: true

    scope :active, -> { where(revoked_at: nil).where("expires_at > ?", Time.current) }

    def self.issue!(user)
        raw_token = generate_raw_token
        record = create!(user: user, token_digest: digest(raw_token), expires_at: TTL.from_now)
        [ record, raw_token ]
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
