module MonthParam
    private

    def parsed_month
        Date.strptime(params[:month], "%Y-%m")
    rescue Date::Error, TypeError
        raise InvalidParameterError.new("month must have the format YYYY-MM", details: { month: params[:month] })
    end
end
