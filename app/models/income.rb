class Income < Movement
    OFFSET_TARGETS = { "movement" => :expenses, "event" => :events, "category" => :categories }.freeze
    OFFSET_AMOUNT_SQL = "(offset_data->>'amount')::numeric".freeze

    before_validation :follow_amount_in_offset
    validate :offset_data_is_valid, if: -> { offset_data && offset_rules_affected? }
    validate :was_not_a_reimbursed_expense, if: -> { persisted? && type_changed? }

    # Runs inside the transaction Rails opens for every save/destroy, so the expense
    # total and the reimbursement are committed or rolled back together.
    after_save :sync_reimbursed_expenses, if: :saved_change_to_offset_data?
    after_destroy :sync_reimbursed_expenses

    # @> (containment) is the operator the GIN index on offset_data can serve.
    scope :offsetting, ->(target_type, target_id) {
        where("offset_data @> ?", { target_type: target_type, target_id: target_id }.to_json)
    }

    def self.offset_amount_sum
        sum(Arel.sql(OFFSET_AMOUNT_SQL))
    end

    def self.offset_total(target_type, target_id)
        offsetting(target_type, target_id).offset_amount_sum
    end

    def offset_data=(value)
        value = value.to_unsafe_h if value.respond_to?(:to_unsafe_h)
        super(value.is_a?(Hash) ? normalize_offset_data(value.stringify_keys) : value)
    end

    private

    def offset_rules_affected?
        new_record? || offset_data_changed? || amount_changed? || currency_changed? || user_id_changed? || type_changed?
    end

    def normalize_offset_data(data)
        data.slice("target_type", "target_id", "amount").merge(
            "target_id" => Integer(data["target_id"], exception: false) || data["target_id"],
            "amount" => normalize_offset_amount(data["amount"])
        )
    end

    def normalize_offset_amount(amount)
        format("%.2f", BigDecimal(amount.to_s))
    rescue ArgumentError
        amount
    end

    def offset_data_is_valid
        return errors.add(:offset_data, "must be an object") unless offset_data.is_a?(Hash)

        target_type, target_id, amount = offset_data.values_at("target_type", "target_id", "amount")
        shape_errors = [
            ("target_type must be one of: #{OFFSET_TARGETS.keys.join(', ')}" unless OFFSET_TARGETS.key?(target_type)),
            ("target_id must be an integer" unless target_id.is_a?(Integer)),
            ("amount must be a number greater than 0" unless amount.is_a?(String) && amount.to_d.positive?)
        ].compact
        shape_errors.each { |message| errors.add(:offset_data, message) }
        return if shape_errors.any?

        errors.add(:offset_data, "amount can't exceed the movement amount") if amount.to_d > self.amount.to_d
        return errors.add(:offset_data, "target must be an expense of the same user") unless offset_target_valid?(target_type, target_id)

        validate_against_expense(target_id, amount.to_d) if target_type == "movement"
    end

    # A reimbursement that covered its whole income keeps doing so when the amount is edited,
    # so the expense's reimbursed_amount follows the new amount instead of going stale.
    def follow_amount_in_offset
        return unless offset_data.is_a?(Hash) && amount_changed? && !offset_data_changed? && amount_was
        return unless offset_data["amount"].to_s.to_d == amount_was.to_d

        self.offset_data = offset_data.merge("amount" => amount)
    end

    # Runs inside the save transaction: FOR UPDATE makes concurrent reimbursements of the same
    # expense wait for each other, so the cap is checked against committed totals on every path.
    def validate_against_expense(expense_id, offset_amount)
        expense = Expense.lock.find(expense_id)
        errors.add(:currency, "must match the reimbursed expense (#{expense.currency})") if currency != expense.currency

        available = expense.available_to_reimburse(expense.reimbursements.where.not(id: id).offset_amount_sum)
        return if offset_amount <= available

        errors.add(:offset_data, "amount exceeds what is left to reimburse on the expense (#{format('%.2f', available)})")
    end

    # becomes!(Income) on an expense would leave its reimbursements pointing to an income.
    def was_not_a_reimbursed_expense
        return unless type_was == "Expense" && Income.offsetting("movement", id).exists?

        errors.add(:kind, "can't change while the expense has reimbursements")
    end

    def offset_target_valid?(target_type, target_id)
        return false unless user

        targets = user.public_send(OFFSET_TARGETS[target_type])
        targets = targets.where(kind: "expense") if target_type == "category"
        targets.exists?(target_id)
    end

    def sync_reimbursed_expenses
        expense_ids = [ offset_data_before_last_save, offset_data ]
            .filter_map { |data| data["target_id"] if data.is_a?(Hash) && data["target_type"] == "movement" }
        Expense.where(id: expense_ids.uniq).find_each(&:recalculate_reimbursed_amount!)
    end
end
