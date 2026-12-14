# Rebuilds the totals from the movements, so a retried or duplicated job leaves the same rows.
# A reimbursement counts in the month its income is dated, not in the month of the expense it covers.
class CalculateMonthlyStats
    def self.call(...) = new(...).call

    # Without it, two jobs of the same month can write in the opposite order they read, leaving the older
    # totals. Read only after taking it; it's released when the transaction ends.
    def self.lock_month!(user_id, month)
        key = "monthly_stats:#{user_id}:#{month.to_date.beginning_of_month.iso8601}"
        MonthlyStat.connection.execute(
            MonthlyStat.sanitize_sql_array([ "SELECT pg_advisory_xact_lock(hashtext(?))", key ])
        )
    end

    def initialize(user:, month:)
        @user = user
        @month = month.to_date.beginning_of_month
    end

    def call
        MonthlyStat.transaction do
            self.class.lock_month!(@user.id, @month)
            rows = totals_by_currency
            MonthlyStat.upsert_all(rows, unique_by: %i[user_id month currency]) if rows.any?
            stats.where.not(currency: rows.pluck(:currency)).delete_all
        end
        stats
    end

    private

    def stats
        @user.monthly_stats.where(month: @month)
    end

    def totals_by_currency
        @user.movements.in_month(@month).group(:currency).pluck(
            :currency,
            Arel.sql("COALESCE(SUM(amount) FILTER (WHERE type = 'Expense'), 0)"),
            Arel.sql("COALESCE(SUM(#{Income::OFFSET_AMOUNT_SQL}) FILTER (WHERE type = 'Income'), 0)"),
            Arel.sql("COALESCE(SUM(amount) FILTER (WHERE type = 'Income'), 0)"),
            Arel.sql("COUNT(*)")
        ).map do |currency, expenses, reimbursed, incomes, count|
            {
                user_id: @user.id, month: @month, currency: currency,
                expenses_total: expenses, reimbursed_total: reimbursed,
                income_total: incomes - reimbursed, movements_count: count
            }
        end
    end
end
