# Every step raises: a write that returned false wouldn't roll the transaction back.
class CreateReimbursement
    def self.call(...) = new(...).call

    def initialize(expense:, attributes:)
        @expense = expense
        @attributes = attributes.to_h.symbolize_keys
    end

    def call
        Movement.transaction do
            # Without the lock, two concurrent reimbursements read the same total and both pass the cap.
            @expense.lock!
            raise ReimbursementExceedsExpenseError.new(@expense, amount) if over_the_total?

            Income.create!(income_attributes)
        end
    end

    private

    def amount
        @amount ||= BigDecimal(@attributes[:amount].to_s)
    rescue ArgumentError
        raise InvalidParameterError.new("amount must be a number", details: { amount: @attributes[:amount] })
    end

    def over_the_total?
        amount > @expense.available_to_reimburse
    end

    def income_attributes
        {
            user: @expense.user,
            amount: amount,
            date: @attributes[:date].presence || Date.current,
            description: @attributes[:description].presence || "Reintegro: #{@expense.description}",
            currency: @expense.currency,
            event: @expense.event,
            beneficiary: @attributes[:beneficiary].presence,
            payment_method: @attributes[:payment_method].presence,
            credit_card: @attributes[:credit_card].presence,
            offset_data: { target_type: "movement", target_id: @expense.id, amount: amount }
        }
    end
end
