class ReimbursementsController < ApplicationController
    def create
        expense = @logged_user.expenses.find(params[:movement_id])
        render_created CreateReimbursement.call(expense: expense, attributes: reimbursement_params)
    end

    private

    def reimbursement_params
        params.require(:amount)
        params.permit(:amount, :date, :description, :beneficiary, :payment_method, :credit_card)
    end
end
