# A random token handed to the client, stored only as its SHA256: a leaked table can't be replayed
# against the API. SHA256 is enough (no bcrypt): 256 random bits leave no dictionary to try.
module DigestedToken
    extend ActiveSupport::Concern

    included do
        validates :token_digest, presence: true, uniqueness: true
    end

    class_methods do
        def generate_raw_token = SecureRandom.urlsafe_base64(32)

        def digest(raw_token) = Digest::SHA256.hexdigest(raw_token.to_s)

        def find_by_raw(raw_token) = find_by(token_digest: digest(raw_token))
    end
end
