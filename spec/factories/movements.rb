FactoryBot.define do
    factory :movement do
        transient do
            kind { "expense" }
        end

        initialize_with { Movement.class_for_kind(kind)&.new || Movement.new }

        user
        date { Date.current }
        sequence(:description) { |n| "movement #{n}" }
        amount { 1500.50 }
        currency { "ARS" }
        category { association :category, user: user, kind: kind }

        trait :income do
            kind { "income" }
        end

        trait :without_category do
            category { nil }
        end

        trait :reimbursement do
            kind { "income" }
            transient do
                offset_target { association :movement, user: user }
            end
            offset_data {
                { target_type: "movement", target_id: offset_target.id, amount: amount }
            }
        end

        factory :expense
        factory :income, traits: [ :income ]
    end
end
