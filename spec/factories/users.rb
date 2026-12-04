FactoryBot.define do
	factory :user do
		email { "user#{SecureRandom.hex(4)}@test.com" }
		sequence(:name) { |n| "name #{n}" }
		password { "password123" }
	end
end
