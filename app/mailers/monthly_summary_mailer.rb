class MonthlySummaryMailer < ApplicationMailer
    helper do
        def money(amount)
            "#{@summary.currency} #{format('%.2f', amount)}"
        end
    end

    def summary(monthly_summary)
        @summary = monthly_summary
        @month_name = I18n.l(monthly_summary.month, format: "%m/%Y")
        mail to: monthly_summary.user.email, subject: "Tu resumen de #{@month_name}"
    end
end
