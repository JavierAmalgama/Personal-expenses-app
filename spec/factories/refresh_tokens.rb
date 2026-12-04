FactoryBot.define do
    factory :refresh_token do
        user
        token_digest { RefreshToken.digest(SecureRandom.urlsafe_base64(32)) }
        expires_at { RefreshToken::TTL.from_now }
    end
end
