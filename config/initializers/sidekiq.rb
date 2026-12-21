# Production has no local Redis to fall back to: a missing REDIS_URL fails the boot.
redis = { url: Rails.env.production? ? ENV.fetch("REDIS_URL") : ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }

Sidekiq.configure_server do |config|
    config.redis = redis
end

Sidekiq.configure_client do |config|
    config.redis = redis
end
