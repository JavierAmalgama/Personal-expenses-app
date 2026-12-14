class MonthlyStat < ApplicationRecord
    belongs_to :user

    def net_spent
        expenses_total - reimbursed_total
    end
end
