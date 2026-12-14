FactoryBot.define do
    factory :monthly_summary do
        user
        month { Date.current.prev_month.beginning_of_month }
        currency { "ARS" }
        budget { 500_000 }
        spent_total { 350_000 }
    end
end
