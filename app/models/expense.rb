class Expense < Movement
    validates :offset_data, absence: { message: "is only allowed on income movements" }
    validate :amount_covers_reimbursements, if: -> { persisted? && amount_changed? }
    validate :currency_fixed_while_reimbursed, if: -> { persisted? && currency_changed? }
    validate :was_not_a_reimbursement, if: -> { persisted? && type_changed? }

    # Each reimbursement has to run its callbacks to recalculate its own month's stats.
    before_destroy :destroy_reimbursements

    def self.recalculate_all_reimbursed_amounts!
        connection.execute(<<~SQL)
            UPDATE movements AS expenses SET reimbursed_amount = totals.amount
            FROM (
                SELECT (offset_data->>'target_id')::bigint AS expense_id, SUM((offset_data->>'amount')::numeric) AS amount
                FROM movements WHERE type = 'Income' AND offset_data->>'target_type' = 'movement' GROUP BY 1
            ) AS totals
            WHERE expenses.id = totals.expense_id AND expenses.type = 'Expense'
        SQL
    end

    def recalculate_reimbursed_amount!
        update_columns(reimbursed_amount: reimbursements.offset_amount_sum)
    end

    def reimbursements
        Income.offsetting("movement", id)
    end

    # What the expense cost the user. A reimbursement pays back the whole expense, so on a shared
    # one only what is left after it is split in half with the other person.
    def net_amount
        net = amount - reimbursed_amount
        shared? ? net / 2 : net
    end

    def available_to_reimburse(already_reimbursed = reimbursed_amount)
        amount - already_reimbursed
    end

    private

    def destroy_reimbursements
        reimbursements.destroy_all
    end

    # Same row lock the reimbursements take, so a reimbursement saved concurrently
    # can't slip in between this check and the commit.
    def amount_covers_reimbursements
        self.class.lock.where(id: id).pluck(:id)
        total = reimbursements.offset_amount_sum
        return if amount.nil? || amount >= total

        errors.add(:amount, "can't be lower than what was already reimbursed (#{format('%.2f', total)})")
    end

    # becomes!(Expense) runs this class's callbacks, so Income's sync would never fix the expense it reimbursed.
    def was_not_a_reimbursement
        return unless type_was == "Income" && offset_data_was.present?

        errors.add(:kind, "can't change while the income reimburses an expense")
    end

    def currency_fixed_while_reimbursed
        errors.add(:currency, "can't change while the expense has reimbursements") if reimbursements.exists?
    end
end
