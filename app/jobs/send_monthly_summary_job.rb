class SendMonthlySummaryJob < ApplicationJob
    queue_as :default

    def perform(user_id, month)
        user = User.includes(:setting).find(user_id)
        return if user.setting&.monthly_budget.blank?

        # create_or_find_by relies on the unique (user_id, month) index; find_or_create_by lets two copies both insert.
        summary = MonthlySummary.create_or_find_by!(user: user, month: month) do |new_summary|
            new_summary.budget = user.setting.monthly_budget
            new_summary.currency = user.setting.budget_currency
        end
        deliver_once(summary)
    end

    private

    # sent_at is set in the same transaction as the delivery: if the mail raises, it stays nil and the retry sends it.
    def deliver_once(summary)
        return if summary.sent?

        stat = CalculateMonthlyStats.call(user: summary.user, month: summary.month).find_by(currency: summary.currency)
        summary.with_lock do
            next if summary.sent?

            summary.update!(spent_total: stat&.net_spent || 0)
            MonthlySummaryMailer.summary(summary).deliver_now
            summary.update!(sent_at: Time.current)
        end
    end
end
