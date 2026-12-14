class MonthlyStatSerializer < ActiveModel::Serializer
    attributes :month, :currency, :expenses_total, :reimbursed_total, :net_spent, :income_total,
        :movements_count, :updated_at

    %i[expenses_total reimbursed_total net_spent income_total].each do |amount|
        define_method(amount) { format("%.2f", object.public_send(amount)) }
    end

    def month
        object.month.strftime("%Y-%m")
    end
end
