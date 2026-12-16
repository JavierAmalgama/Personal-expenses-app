# One query: the database groups the month's expenses by root category and currency, so the response
# costs the same with 10 expenses or 10.000. A subcategory's expenses add up in its parent.
class CategoryTotals
    ROOT_ID_SQL = "COALESCE(categories.parent_id, categories.id)".freeze

    def self.call(...) = new(...).call

    def initialize(user:, month:)
        @user = user
        @month = month.to_date.beginning_of_month
    end

    def call
        @user.movements.of_kind("expense").in_month(@month)
            .left_joins(:category)
            .joins("LEFT JOIN categories roots ON roots.id = #{ROOT_ID_SQL}")
            .group("roots.id", "roots.name", "movements.currency")
            .order("movements.currency", Arel.sql("SUM(movements.amount) DESC"), "roots.name")
            .pluck("roots.id", "roots.name", "movements.currency", Arel.sql("SUM(movements.amount)"), Arel.sql("COUNT(*)"))
            .map do |category_id, category, currency, total, count|
                {
                    category_id: category_id, category: category, currency: currency,
                    expenses_total: format("%.2f", total), movements_count: count
                }
            end
    end
end
