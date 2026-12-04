module AccessToken
    TTL = 15.minutes
    ALGORITHM = "HS256".freeze

    # Returns [token, expires_at].
    def self.encode(user)
        now = Time.current
        expires_at = now + TTL
        payload = { sub: user.id, iat: now.to_i, exp: expires_at.to_i, jti: SecureRandom.uuid }
        [ JWT.encode(payload, secret, ALGORITHM), expires_at ]
    end

    # expired_token tells the client to refresh; invalid_token sends it back to login.
    def self.user_id!(token)
        payload, = JWT.decode(token, secret, true, algorithm: ALGORITHM, required_claims: %w[sub exp])
        payload["sub"]
    rescue JWT::ExpiredSignature
        raise UnauthorizedError.new("Token has expired", code: :expired_token)
    rescue JWT::DecodeError
        raise UnauthorizedError.new("Token is invalid", code: :invalid_token)
    end

    def self.secret
        ENV.fetch("JWT_SECRET") { Rails.application.secret_key_base }
    end
end
