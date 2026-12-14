class MonthlySummary < ApplicationRecord
    belongs_to :user

    def sent?
        sent_at.present?
    end

    def remaining_budget
        budget - spent_total.to_d
    end
end
