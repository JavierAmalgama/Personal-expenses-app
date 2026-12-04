require "swagger_helper"

RSpec.describe ReimbursementsController, type: :request do
    path "/movements/{movement_id}/reimbursements" do
        parameter name: :movement_id, in: :path, schema: { type: :integer }, description: "Id of the expense to reimburse"

        post "Reimburse an expense" do
            security [ token_header: [] ]
            description "Creates an income that offsets part of an expense and updates the expense's reimbursed_amount. " \
                "The income always takes the expense currency. " \
                "Both writes happen in one transaction: if any of them fails, nothing is saved."
            tags "Movements"

            parameter name: :reimbursement_params, in: :body, schema: {
                type: :object,
                properties: {
                    amount: { type: :number, example: 4000 },
                    date: { type: :string, format: :date, description: "Defaults to today" },
                    description: { type: :string, description: "Defaults to \"Reintegro: <expense description>\"" },
                    beneficiary: { type: :string, description: "Who is reimbursing" },
                    payment_method: { type: :string, enum: Movement.payment_methods.keys, description: "How the money came back" },
                    credit_card: { type: :string, enum: Movement.credit_cards.keys, description: "Required when payment_method is credit_card" }
                },
                required: %i[amount]
            }

            let(:owner) { create :user }
            let(:expense) { create :expense, user: owner, amount: 10_000, description: "Cena" }
            let(:movement_id) { expense.id }
            let(:reimbursement_params) { { amount: 4000, date: "2026-11-20", beneficiary: "Juan", payment_method: "transfer" } }

            shared_context "as the expense owner" do
                include_context "with valid token"
                let(:token) { create :users_token, user: owner }
            end

            response 201, "Reimbursement created" do
                include_context "as the expense owner"
                schema raw_object_schema(:movement)

                it "creates the income and updates the expense" do
                    expect { send_request }.to change(Income, :count).by(1)
                    expect_object_response(Income.last)
                    expect(JSON.parse(response.body)).to include(
                        "kind" => "income", "amount" => "4000.00", "description" => "Reintegro: Cena",
                        "beneficiary" => "Juan", "payment_method" => "transfer",
                        "offset_data" => { "target_type" => "movement", "target_id" => expense.id, "amount" => "4000.00" }
                    )
                    expect(expense.reload.reimbursed_amount).to eq 4000
                end
            end

            response 404, "Expense not found" do
                include_context "as the expense owner"
                schema error_response_schema

                context "when the expense belongs to another user" do
                    let(:expense) { create :expense }

                    it "responds not found" do
                        send_request
                        expect_error_response("not_found", "Expense not found")
                    end
                end

                context "when the movement is an income" do
                    let(:expense) { create :income, user: owner }

                    it "responds not found" do
                        send_request
                        expect_error_response("not_found", "Expense not found")
                    end
                end
            end

            response 422, "Invalid reimbursement" do
                include_context "as the expense owner"
                schema error_response_schema

                context "when it exceeds what's left to reimburse" do
                    before { create :movement, :reimbursement, user: owner, offset_target: expense, amount: 7000 }

                    it "responds with the available amount and saves nothing" do
                        expect { send_request }.not_to change(Income, :count)
                        expect_error_response("reimbursement_exceeds_expense",
                            "The reimbursement exceeds what is left to reimburse on the expense",
                            { amount: "4000.00", available: "3000.00" })
                        expect(expense.reload.reimbursed_amount).to eq 7000
                    end
                end

                context "when the payment method is unknown" do
                    let(:reimbursement_params) { { amount: 4000, payment_method: "bitcoin" } }

                    it "responds with the validation errors and saves nothing" do
                        expect { send_request }.not_to change(Income, :count)
                        expect(response_error["details"]).to include("payment_method")
                        expect(expense.reload.reimbursed_amount).to eq 0
                    end
                end

                context "when the income is invalid" do
                    let(:reimbursement_params) { { amount: 4000, date: "not-a-date" } }

                    it "responds with the validation errors and saves nothing" do
                        expect { send_request }.not_to change(Income, :count)
                        expect(response_error["code"]).to eq "validation_failed"
                        expect(response_error["details"]).to include("date")
                    end
                end
            end

            response 400, "Missing amount" do
                include_context "as the expense owner"
                schema error_response_schema
                let(:reimbursement_params) { { date: "2026-11-20" } }

                it "responds parameter missing" do
                    send_request
                    expect(response_error["code"]).to eq "parameter_missing"
                end
            end

            include_examples "requires authorization"
        end
    end
end
