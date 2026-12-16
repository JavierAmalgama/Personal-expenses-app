require "swagger_helper"

RSpec.describe CategoryTotalsController, type: :request do
    path "/category_totals" do
        get "Get expenses by category" do
            security [ bearer_auth: [] ]
            description "Returns the logged user's expenses of a month grouped by root category and currency, " \
                "highest first within each currency. A subcategory's expenses count in its parent."
            tags "Monthly stats"
            parameter name: :month, in: :query, required: true, schema: { type: :string, example: "2026-10" }

            let(:month) { "2026-10" }

            response 200, "Success" do
                include_context "with valid token"
                schema raw_collection_schema(:category_total)

                let(:user) { logged_user }
                let(:housing) { create :category, user: user, name: "Vivienda" }
                let(:rent) { create :category, user: user, name: "Alquiler", parent: housing }
                let(:food) { create :category, user: user, name: "Comida" }

                before do
                    october = Date.new(2026, 10, 10)
                    create :expense, user: user, date: october, amount: 500_000, category: rent
                    create :expense, user: user, date: october, amount: 20_000, category: housing
                    create :expense, user: user, date: october, amount: 80_000, category: food
                    create :expense, user: user, date: october, amount: 40, currency: "USD", category: food
                    create :expense, :without_category, user: user, date: october, amount: 1_000
                    create :income, user: user, date: october, amount: 900_000
                    create :expense, user: user, date: Date.new(2026, 11, 1), amount: 7, category: food
                    create :expense, date: october, amount: 777
                end

                it "responds with the month's expenses by root category and currency" do
                    send_request
                    expect(response_json).to eq [
                        { "category_id" => housing.id, "category" => "Vivienda", "currency" => "ARS", "expenses_total" => "520000.00", "movements_count" => 2 },
                        { "category_id" => food.id, "category" => "Comida", "currency" => "ARS", "expenses_total" => "80000.00", "movements_count" => 1 },
                        { "category_id" => nil, "category" => nil, "currency" => "ARS", "expenses_total" => "1000.00", "movements_count" => 1 },
                        { "category_id" => food.id, "category" => "Comida", "currency" => "USD", "expenses_total" => "40.00", "movements_count" => 1 }
                    ]
                end

                it "runs the same number of queries whatever the number of expenses" do
                    queries_with_few = count_queries { send_request }.size
                    5.times { create :expense, user: user, date: Date.new(2026, 10, 2), category: rent }
                    expect(count_queries { send_request }.size).to eq queries_with_few
                end
            end

            response 422, "Invalid month" do
                include_context "with valid token"
                schema error_response_schema

                let(:month) { "octubre" }

                it "responds invalid parameter" do
                    send_request
                    expect_error_response("invalid_parameter", "month must have the format YYYY-MM", { month: "octubre" })
                end
            end

            include_examples "requires authorization"
        end
    end
end
