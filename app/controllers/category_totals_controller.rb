class CategoryTotalsController < ApplicationController
    include MonthParam

    def index
        render_successful_response CategoryTotals.call(user: @logged_user, month: parsed_month)
    end
end
