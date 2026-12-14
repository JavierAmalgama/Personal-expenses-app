class ScheduleMonthlySummariesJob < ApplicationJob
    queue_as :default

    def perform
        month = Date.current.prev_month.beginning_of_month
        users_with_budget.ids.each_slice(500) do |user_ids|
            ActiveJob.perform_all_later(user_ids.map { |user_id| SendMonthlySummaryJob.new(user_id, month) })
        end
    end

    private

    def users_with_budget
        User.joins(:setting).where.not(user_settings: { monthly_budget: nil })
    end
end
