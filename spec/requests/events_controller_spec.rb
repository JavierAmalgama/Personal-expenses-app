require "swagger_helper"

RSpec.describe EventsController, type: :request do

    path "/events" do
        get "Get events" do
            security [ bearer_auth: [] ]
            description "Returns the logged user's events, ordered by name"
            tags "Events"

            response 200, "Success" do
                include_context "with valid token"
                schema raw_collection_schema(:event)

                let!(:trip) { create :event, user: logged_user, name: "Viaje" }
                let!(:asado) { create :event, user: logged_user, name: "Asado" }
                let!(:other_user_event) { create :event, name: "Ajeno" }

                it "responds with only the user's events ordered by name" do
                    send_request
                    expect_collection_response([ asado, trip ])
                end
            end

            include_examples "requires authorization"
        end

        post "Create event" do
            security [ bearer_auth: [] ]
            description "Creates an event for the logged user"
            tags "Events"

            parameter name: :event_params, in: :body, schema: {
                type: :object, properties: { name: { type: :string } }, required: %i[name]
            }

            let(:event_params) { { name: "Vacaciones" } }

            response 201, "Event created" do
                include_context "with valid token"
                schema raw_object_schema(:event)

                it "creates it for the logged user" do
                    send_request
                    expect_object_response(Event.last)
                    expect(Event.last).to have_attributes(name: "Vacaciones", user: logged_user)
                end
            end

            response 422, "Invalid event" do
                include_context "with valid token"
                schema error_response_schema

                let(:event_params) { { name: "" } }

                it "doesn't create it" do
                    expect { send_request }.not_to change(Event, :count)
                    expect(response_error["code"]).to eq "validation_failed"
                end
            end

            include_examples "requires authorization"
        end
    end

    path "/events/{id}" do
        parameter name: :id, in: :path, schema: { type: :integer }

        let(:owner) { create :user }
        let(:event) { create :event, user: owner }
        let(:id) { event.id }

        shared_context "as the event owner" do
            include_context "with valid token"
            let(:logged_user) { owner }
        end

        shared_examples "not found event" do
            response 404, "Event not found" do
                include_context "as the event owner"
                schema error_response_schema

                context "when it belongs to another user" do
                    let(:event) { create :event }

                    it "responds not found" do
                        send_request
                        expect_error_response("not_found", "Event not found")
                    end
                end

                context "when it doesn't exist" do
                    let(:id) { invalid_id_for(Event) }

                    it "responds not found" do
                        send_request
                        expect_error_response("not_found", "Event not found")
                    end
                end
            end
        end

        get "Get specific event" do
            security [ bearer_auth: [] ]
            description "Returns an event of the logged user"
            tags "Events"

            response 200, "Success" do
                include_context "as the event owner"
                schema raw_object_schema(:event)

                it "responds with the event" do
                    send_request
                    expect_object_response(event)
                end
            end

            include_examples "not found event"
            include_examples "requires authorization"
        end

        patch "Update event" do
            security [ bearer_auth: [] ]
            description "Renames an event of the logged user"
            tags "Events"

            parameter name: :event_params, in: :body, schema: { type: :object, properties: { name: { type: :string } } }

            let(:event_params) { { name: "Nuevo nombre" } }

            response 200, "Event updated" do
                include_context "as the event owner"
                schema raw_object_schema(:event)

                it "renames it" do
                    send_request
                    expect(event.reload.name).to eq "Nuevo nombre"
                    expect_object_response(event)
                end
            end

            include_examples "not found event"
            include_examples "requires authorization"
        end

        delete "Delete event" do
            security [ bearer_auth: [] ]
            description "Deletes an event of the logged user. Its movements stay, without event"
            tags "Events"

            response 204, "Event deleted" do
                include_context "as the event owner"

                let!(:movement) { create :movement, user: owner, event: event }

                it "deletes it and keeps its movements" do
                    send_request
                    expect_no_content_response
                    expect(Event.exists?(event.id)).to eq false
                    expect(movement.reload.event_id).to be_nil
                end
            end

            include_examples "not found event"
            include_examples "requires authorization"
        end
    end
end
