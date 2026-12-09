FactoryBot.define do
    factory :identity do
        user
        provider { "google_oauth2" }
        sequence(:uid) { |n| "google-uid-#{n}" }
        email { user.email }
    end
end
