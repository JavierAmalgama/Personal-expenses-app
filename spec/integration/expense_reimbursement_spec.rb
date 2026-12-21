require "rails_helper"

RSpec.describe "Reimbursing an expense", type: :request do
    let(:credentials) { { email: "javi@example.com", password: "una-clave-segura" } }

    before do
        sign_up(name: "Javi", **credentials)
        log_in(**credentials)
    end

    def create_expense(shared:)
        api_post("/movements", params: {
            kind: "expense", date: "2026-11-14", description: "Cena", amount: 10_000, currency: "ARS", shared: shared
        })
    end

    def reimburse(expense, amount)
        api_post("/movements/#{expense['id']}/reimbursements", params: { amount: amount, date: "2026-11-20" })
    end

    it "takes the reimbursement off what the expense cost" do
        expense = create_expense(shared: false)
        reimburse(expense, 4000)
        expect(response).to have_http_status(:created)

        expect(api_get("/movements/#{expense['id']}")).to include("reimbursed_amount" => "4000.00", "net_amount" => "6000.00")
    end

    it "splits what is left after the reimbursement when the expense is shared" do
        expense = create_expense(shared: true)
        reimburse(expense, 4000)

        expect(api_get("/movements/#{expense['id']}")).to include("reimbursed_amount" => "4000.00", "net_amount" => "3000.00")
    end

    it "lists the reimbursement in its month next to the expense" do
        expense = create_expense(shared: false)
        income = reimburse(expense, 4000)

        november = api_get("/movements", params: { month: "2026-11" })

        expect(november.pluck("id")).to contain_exactly(expense["id"], income["id"])
        expect(november.find { |movement| movement["id"] == income["id"] }).to include(
            "kind" => "income", "net_amount" => nil,
            "offset_data" => { "target_type" => "movement", "target_id" => expense["id"], "amount" => "4000.00" }
        )
    end

    it "rejects reimbursing more than what is left and leaves the expense as it was" do
        expense = create_expense(shared: false)
        reimburse(expense, 7000)

        expect { reimburse(expense, 3500) }.not_to change(Income, :count)
        expect(response).to have_http_status(:unprocessable_entity)
        expect(api_get("/movements/#{expense['id']}")).to include("reimbursed_amount" => "7000.00", "net_amount" => "3000.00")
    end
end
