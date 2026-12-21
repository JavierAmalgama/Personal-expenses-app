require "swagger_helper"

RSpec.describe MovementsController, type: :request do
    movement_body_properties = {
        kind: { type: :string, enum: Movement::KINDS.keys },
        date: { type: :string, format: :date },
        description: { type: :string },
        amount: { type: :number },
        currency: { type: :string, enum: Movement::SUPPORTED_CURRENCIES },
        category_id: { type: :integer },
        event_id: { type: :integer },
        payment_method: { type: :string, enum: Movement.payment_methods.keys },
        credit_card: { type: :string, enum: Movement.credit_cards.keys },
        beneficiary: { type: :string },
        notes: { type: :string },
        shared: { type: :boolean },
        offset_data: {
            type: :object,
            properties: {
                target_type: { type: :string, enum: Income::OFFSET_TARGETS.keys },
                target_id: { type: :integer },
                amount: { type: :number }
            }
        }
    }

    path "/movements" do
        get "Get movements" do
            security [ bearer_auth: [] ]
            description "Returns the logged user's movements, newest first. Filters can be combined."
            tags "Movements"

            parameter name: :month, in: :query, required: false, schema: { type: :string, example: "2026-10" }
            parameter name: :category_id, in: :query, required: false, schema: { type: :integer },
                description: "Includes the movements of its subcategories"
            parameter name: :kind, in: :query, required: false, schema: { type: :string, enum: Movement::KINDS.keys }
            parameter name: :q, in: :query, required: false, schema: { type: :string, example: "super" },
                description: "Case-insensitive search in the description"

            let(:month) { nil }
            let(:category_id) { nil }
            let(:kind) { nil }
            let(:q) { nil }

            response 200, "Success" do
                include_context "with valid token"
                schema raw_collection_schema(:movement)

                let(:user) { logged_user }
                let(:housing) { create :category, user: user, name: "Vivienda" }
                let(:rent) { create :category, user: user, name: "Alquiler", parent: housing }
                let!(:october_rent) { create :movement, user: user, date: Date.new(2026, 10, 5), category: rent }
                let!(:october_salary) { create :movement, :income, user: user, date: Date.new(2026, 10, 1) }
                let!(:september_groceries) { create :movement, user: user, date: Date.new(2026, 9, 20) }
                let!(:other_user_movement) { create :movement, date: Date.new(2026, 10, 5) }

                context "without filters" do
                    it "responds with the user's movements ordered by date desc" do
                        send_request
                        expect_collection_response([ october_rent, october_salary, september_groceries ])
                    end
                end

                context "with movements in events" do
                    let(:trip) { create :event, user: user, name: "Viaje a Mendoza" }
                    let(:wedding) { create :event, user: user, name: "Casamiento" }
                    let!(:trip_hotel) { create :movement, user: user, date: Date.new(2026, 11, 2), event: trip }
                    let!(:wedding_gift) { create :movement, user: user, date: Date.new(2026, 11, 1), event: wedding }

                    it "responds with each movement's event" do
                        send_request
                        expect(response_json.first(2).pluck("event")).to eq [
                            { "id" => trip.id, "name" => "Viaje a Mendoza" },
                            { "id" => wedding.id, "name" => "Casamiento" }
                        ]
                        expect(response_json.drop(2).pluck("event")).to all(be_nil)
                    end

                    it "runs the same number of queries whatever the number of movements" do
                        queries_with_few = count_queries { send_request }.size
                        3.times { create :movement, user: user, event: create(:event, user: user), category: rent }
                        expect(count_queries { send_request }.size).to eq queries_with_few
                    end
                end

                context "filtering by month" do
                    let(:month) { "2026-10" }

                    it "responds with the movements of that month" do
                        send_request
                        expect_collection_response([ october_rent, october_salary ])
                    end
                end

                context "filtering by a month without movements" do
                    let(:month) { "2026-12" }

                    it "responds with an empty collection" do
                        send_request
                        expect_collection_response([])
                    end
                end

                context "filtering by category" do
                    let(:category_id) { rent.id }

                    it "responds with the movements of that category" do
                        send_request
                        expect_collection_response([ october_rent ])
                    end
                end

                context "filtering by a root category" do
                    let(:category_id) { housing.id }

                    it "responds with the movements of the category and its subcategories" do
                        send_request
                        expect_collection_response([ october_rent ])
                    end
                end

                context "filtering by kind" do
                    let(:kind) { "income" }

                    it "responds with the movements of that kind" do
                        send_request
                        expect_collection_response([ october_salary ])
                    end
                end

                context "combining filters" do
                    let(:month) { "2026-10" }
                    let(:kind) { "expense" }

                    it "responds with the movements matching all filters" do
                        send_request
                        expect_collection_response([ october_rent ])
                    end
                end

                context "searching by description" do
                    let!(:groceries) { create :movement, user: user, date: Date.new(2026, 8, 1), description: "Compra Supermercado Día" }
                    let(:q) { "super" }

                    it "responds with the movements whose description contains the text, ignoring case" do
                        send_request
                        expect_collection_response([ groceries ])
                    end
                end

                context "searching with SQL in the text" do
                    let(:q) { "') OR 1=1 --" }

                    it "treats it as text and never returns movements of other users" do
                        send_request
                        expect(response).to have_http_status(:ok)
                        expect_collection_response([])
                    end
                end

                context "searching with LIKE wildcards" do
                    let!(:installment) { create :movement, user: user, date: Date.new(2026, 8, 2), description: "Cuota_3 heladera" }
                    let!(:lookalike) { create :movement, user: user, date: Date.new(2026, 8, 1), description: "Cuota 3 lavarropas" }
                    let(:q) { "cuota_3" }

                    it "matches the wildcards literally" do
                        send_request
                        expect_collection_response([ installment ])
                    end
                end
            end

            response 422, "Invalid filter" do
                include_context "with valid token"
                schema error_response_schema

                context "when month has an invalid format" do
                    let(:month) { "octubre" }

                    it "responds with invalid parameter" do
                        send_request
                        expect_error_response("invalid_parameter", "month must have the format YYYY-MM", { month: "octubre" })
                    end
                end

                context "when kind is invalid" do
                    let(:kind) { "transfer" }

                    it "responds with invalid parameter" do
                        send_request
                        expect_error_response("invalid_parameter", "kind must be one of: income, expense", { kind: "transfer" })
                    end
                end
            end

            include_examples "requires authorization"
        end

        post "Create movement" do
            security [ bearer_auth: [] ]
            description "Creates a movement for the logged user"
            tags "Movements"

            parameter name: :movement_params, in: :body, schema: {
                type: :object,
                properties: movement_body_properties,
                required: %i[kind date description amount]
            }

            let(:user) { create :user }
            let(:groceries) { create :category, :subcategory, user: user, name: "Almacén" }
            let(:trip) { create :event, user: user }
            let(:movement_params) { {
                kind: "expense",
                date: "2026-10-14",
                description: "Compra semanal",
                amount: 23450.75,
                currency: "ARS",
                category_id: groceries.id,
                event_id: trip.id,
                payment_method: "credit_card",
                credit_card: "mercado_pago",
                beneficiary: "Coto",
                notes: "Con descuento",
                shared: true
            } }

            response 201, "Movement created" do
                include_context "with valid token"
                let(:logged_user) { user }
                schema raw_object_schema(:movement)

                let(:created_movement) { Movement.last }

                it "responds with created movement" do
                    send_request
                    expect_object_response(created_movement)
                end

                it "assigns attributes correctly" do
                    send_request
                    expect(created_movement).to have_attributes(
                        user: logged_user,
                        kind: "expense",
                        date: Date.new(2026, 10, 14),
                        description: "Compra semanal",
                        amount: BigDecimal("23450.75"),
                        currency: "ARS",
                        category: groceries,
                        event: trip,
                        payment_method: "credit_card",
                        credit_card: "mercado_pago",
                        beneficiary: "Coto",
                        notes: "Con descuento",
                        shared: true
                    )
                end

                context "with a reimbursement" do
                    let(:expense) { create :movement, user: user, amount: 50_000 }
                    let(:movement_params) { {
                        kind: "income",
                        date: "2026-10-20",
                        description: "Reintegro Coto",
                        amount: 5000,
                        offset_data: { target_type: "movement", target_id: expense.id, amount: 5000 }
                    } }

                    it "stores the offset data" do
                        send_request
                        expect(created_movement.offset_data).to eq(
                            "target_type" => "movement", "target_id" => expense.id, "amount" => "5000.00"
                        )
                        expect(JSON.parse(response.body)["offset_data"]["amount"]).to eq "5000.00"
                    end
                end
            end

            response 422, "Invalid movement" do
                include_context "with valid token"
                let(:logged_user) { user }
                schema error_response_schema

                context "with several invalid fields" do
                    let(:movement_params) { { kind: "gift", amount: -10 } }

                    it "doesn't create the movement" do
                        expect { send_request }.not_to change(Movement, :count)
                        expect(response_error["code"]).to eq "validation_failed"
                        expect(response_error["details"].keys).to include("kind", "date", "description", "amount")
                    end
                end

                context "with a negative amount" do
                    let(:movement_params) { super().merge(amount: -5) }

                    it "responds with the amount error" do
                        send_request
                        expect_error_response("validation_failed", "Validation failed: Amount must be greater than 0",
                            { amount: [ "must be greater than 0" ] })
                    end
                end

                context "without description" do
                    let(:movement_params) { super().except(:description) }

                    it "responds with the description error" do
                        send_request
                        expect_error_response("validation_failed", "Validation failed: Description can't be blank",
                            { description: [ "can't be blank" ] })
                    end
                end

                context "with a category of another user" do
                    let(:movement_params) { super().merge(category_id: create(:category).id) }

                    it "responds with the category error" do
                        send_request
                        expect_error_response("validation_failed", "Validation failed: Category must belong to the same user",
                            { category: [ "must belong to the same user" ] })
                    end
                end

                context "with offset data on an expense" do
                    let(:movement_params) { super().merge(offset_data: { target_type: "event", target_id: trip.id, amount: 100 }) }

                    it "responds with the offset data error" do
                        send_request
                        expect_error_response("validation_failed", "Validation failed: Offset data is only allowed on income movements",
                            { offset_data: [ "is only allowed on income movements" ] })
                    end
                end

                context "with an unsupported currency" do
                    let(:movement_params) { super().merge(currency: "EUR") }

                    it "responds with the currency error" do
                        send_request
                        expect_error_response("validation_failed", "Validation failed: Currency must be one of: ARS, USD",
                            { currency: [ "must be one of: ARS, USD" ] })
                    end
                end
            end

            include_examples "requires authorization"
        end
    end

    path "/movements/{id}" do
        parameter name: :id, in: :path, schema: { type: :integer }

        let(:owner) { create :user }
        let(:movement) { create :movement, user: owner }
        let(:id) { movement.id }

        shared_context "as the movement owner" do
            include_context "with valid token"
            let(:logged_user) { owner }
        end

        shared_examples "not found movement" do
            response 404, "Movement not found" do
                include_context "as the movement owner"
                schema error_response_schema

                context "when it belongs to another user" do
                    let(:movement) { create :movement }

                    it "responds not found" do
                        send_request
                        expect_error_response("not_found", "Movement not found")
                    end
                end

                context "when it doesn't exist" do
                    let(:id) { invalid_id_for(Movement) }

                    it "responds not found" do
                        send_request
                        expect_error_response("not_found", "Movement not found")
                    end
                end
            end
        end

        get "Get specific movement" do
            security [ bearer_auth: [] ]
            description "Returns a movement of the logged user"
            tags "Movements"

            response 200, "Success" do
                include_context "as the movement owner"
                schema raw_object_schema(:movement)

                it "responds with required movement" do
                    send_request
                    expect_object_response(movement)
                end
            end

            include_examples "not found movement"
            include_examples "requires authorization"
        end

        patch "Update movement" do
            security [ bearer_auth: [] ]
            description "Updates a movement of the logged user"
            tags "Movements"

            parameter name: :movement_params, in: :body, schema: {
                type: :object,
                properties: movement_body_properties
            }

            let(:movement_params) { { description: "Nueva descripción", amount: 99.9, shared: true } }

            response 200, "Movement updated" do
                include_context "as the movement owner"
                schema raw_object_schema(:movement)

                it "responds with updated movement" do
                    send_request
                    expect_object_response(movement.reload)
                end

                it "updates only the given attributes" do
                    send_request
                    expect(movement.reload).to have_attributes(
                        description: "Nueva descripción",
                        amount: BigDecimal("99.9"),
                        shared: true,
                        category: movement.category
                    )
                end

                context "when the kind changes" do
                    let(:movement_params) { { kind: "income", category_id: nil } }

                    it "turns the expense into an income" do
                        send_request
                        expect(Movement.find(movement.id)).to be_an(Income)
                        expect(JSON.parse(response.body)["kind"]).to eq "income"
                    end
                end
            end

            response 422, "Invalid movement" do
                include_context "as the movement owner"
                schema error_response_schema

                let(:movement_params) { { amount: 0 } }

                context "when a reimbursement is edited over the expense total" do
                    let(:expense) { create :expense, user: owner, amount: 10_000 }
                    let(:movement) { create :movement, :reimbursement, user: owner, offset_target: expense, amount: 7000 }
                    let(:movement_params) { { amount: 12_000 } }

                    it "rejects it and keeps the expense total" do
                        send_request
                        expect(response_error["details"]["offset_data"]).to include(a_string_matching(/exceeds what is left/))
                        expect(expense.reload.reimbursed_amount).to eq 7000
                    end
                end

                context "when a reimbursed expense is lowered below its reimbursements" do
                    let(:movement) { create :expense, user: owner, amount: 10_000 }
                    let(:movement_params) { { amount: 5000 } }

                    before { create :movement, :reimbursement, user: owner, offset_target: movement, amount: 6000 }

                    it "rejects it and keeps the amount" do
                        send_request
                        expect(response_error["details"]["amount"]).to include(a_string_matching(/already reimbursed/))
                        expect(movement.reload.amount).to eq 10_000
                    end
                end

                context "when the new kind doesn't match the category" do
                    let(:movement_params) { { kind: "income" } }

                    it "keeps it as an expense" do
                        send_request
                        expect(response_error["details"]).to include("category")
                        expect(Movement.find(movement.id)).to be_an(Expense)
                    end
                end

                it "doesn't update the movement" do
                    send_request
                    expect(movement.reload.amount).to eq BigDecimal("1500.50")
                end
            end

            include_examples "not found movement"
            include_examples "requires authorization"
        end

        delete "Delete movement" do
            security [ bearer_auth: [] ]
            description "Deletes a movement of the logged user. Deleting an expense also deletes its reimbursements, in the same transaction."
            tags "Movements"

            response 204, "Movement deleted" do
                include_context "as the movement owner"

                it "deletes the movement" do
                    send_request
                    expect(Movement.exists?(movement.id)).to eq false
                    expect_no_content_response
                end

                context "when the expense has reimbursements" do
                    let!(:reimbursement) { create :movement, :reimbursement, user: owner, offset_target: movement, amount: 500 }

                    it "deletes its reimbursements too" do
                        send_request
                        expect(Movement.exists?(reimbursement.id)).to eq false
                        expect_no_content_response
                    end
                end
            end

            include_examples "not found movement"
            include_examples "requires authorization"
        end
    end

    describe "GET /movements with q that is not text" do
        let(:headers) { { "Authorization" => bearer(access_token_for(create(:user))) } }

        it "responds with invalid parameter" do
            get "/movements", params: { q: [ "super" ] }, headers: headers
            expect(response).to have_http_status(:unprocessable_entity)

            get "/movements", params: { q: { text: "super" } }, headers: headers

            expect(response).to have_http_status(:unprocessable_entity)
            expect(response_error).to include("code" => "invalid_parameter", "message" => "q must be a text")
        end
    end
end
