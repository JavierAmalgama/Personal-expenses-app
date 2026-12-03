class ReimbursementExceedsExpenseError < ApiError
    def initialize(expense, amount)
        available = expense.available_to_reimburse
        super("The reimbursement exceeds what is left to reimburse on the expense",
            code: :reimbursement_exceeds_expense, status: :unprocessable_entity,
            details: { amount: format("%.2f", amount), available: format("%.2f", available) })
    end
end
