class RecalculateMonthlyStatsJob < ApplicationJob
    queue_as :default

    def perform(user_id, month)
        CalculateMonthlyStats.call(user: User.find(user_id), month: month)
    end
end
