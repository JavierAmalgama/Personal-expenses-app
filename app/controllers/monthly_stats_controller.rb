class MonthlyStatsController < ApplicationController
    include MonthParam

    def index
        render_collection @logged_user.monthly_stats.where(month: parsed_month).order(:currency)
    end
end
