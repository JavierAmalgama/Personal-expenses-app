require "swagger_helper"

RSpec.describe MonthlyStatsController, type: :request do
    path "/monthly_stats" do
        get "Get monthly stats" do
            security [ bearer_auth: [] ]
            description "Returns the logged user's totals for a month, one entry per currency. " \
                "They're recalculated in the background after every change, so they can trail a just-saved movement by a few seconds."
            tags "Monthly stats"
            parameter name: :month, in: :query, required: true, schema: { type: :string, example: "2026-10" }

            let(:month) { "2026-10" }

            response 200, "Success" do
                include_context "with valid token"
                schema raw_collection_schema(:monthly_stat)

                before do
                    perform_enqueued_jobs do
                        create :expense, user: logged_user, date: Date.new(2026, 10, 3), amount: 1000
                        create :expense, user: logged_user, date: Date.new(2026, 10, 4), amount: 30, currency: "USD"
                        create :expense, user: logged_user, date: Date.new(2026, 11, 4), amount: 5
                        create :expense, date: Date.new(2026, 10, 3), amount: 777
                    end
                end

                it "responds with the month's totals of the user, by currency" do
                    send_request
                    expect_collection_response(logged_user.monthly_stats.where(month: Date.new(2026, 10, 1)).order(:currency))
                    expect(response_json.pluck("currency", "net_spent")).to eq [ %w[ARS 1000.00], %w[USD 30.00] ]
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
