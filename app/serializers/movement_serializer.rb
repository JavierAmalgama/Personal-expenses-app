class MovementSerializer < ActiveModel::Serializer
    attributes :id, :kind, :date, :description, :amount, :currency, :category_id, :category,
        :subcategory, :event_id, :event, :payment_method, :credit_card, :beneficiary, :notes, :shared,
        :offset_data, :reimbursed_amount, :net_amount

    def amount
        format("%.2f", object.amount)
    end

    def reimbursed_amount
        format("%.2f", object.reimbursed_amount)
    end

    def net_amount
        format("%.2f", object.net_amount) if object.is_a?(Expense)
    end

    def category
        root_category&.name
    end

    def event
        object.event && { id: object.event.id, name: object.event.name }
    end

    def subcategory
        object.category&.parent ? object.category.name : nil
    end

    private

    def root_category
        object.category&.parent || object.category
    end
end
