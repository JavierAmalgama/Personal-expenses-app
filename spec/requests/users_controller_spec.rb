require "swagger_helper"

RSpec.describe UsersController, type: :request do
    path "/users" do
        post "Sign up" do
            description "Creates a new user. Public: then log in with POST /session"
            tags "Users"

            parameter name: :user_params, in: :body, schema: {
                type: :object,
                properties: {
                    name: { type: :string },
                    email: { type: :string },
                    password: { type: :string, minLength: User::PASSWORD_MIN_LENGTH }
                },
                required: %i[name email password]
            }

            let(:name) { "My name" }
            let(:email) { "my_email@email.com" }
            let(:password) { "password123" }
            let(:user_params) { { name: name, email: email, password: password } }

            response 201, "User created" do
                schema raw_object_schema(:user)

                let(:created_user) { User.last }

                it "responds with created user, without the password" do
                    send_request
                    expect_object_response(created_user)
                    expect(response_json.keys).not_to include("password_digest")
                end

                it "assigns attributes and hashes the password" do
                    send_request
                    expect(created_user).to have_attributes(name: name, email: email)
                    expect(created_user.password_digest).not_to eq password
                    expect(created_user.authenticate(password)).to eq created_user
                end
            end

            response 422, "Invalid user" do
                schema error_response_schema

                context "with an invalid email" do
                    let(:email) { "not-an-email" }

                    it "doesn't create the user" do
                        expect { send_request }.not_to change(User, :count)
                        expect(response_error["code"]).to eq "validation_failed"
                        expect(response_error["details"].keys).to eq [ "email" ]
                    end
                end

                context "without password" do
                    let(:user_params) { { name: name, email: email } }

                    it "doesn't create the user" do
                        expect { send_request }.not_to change(User, :count)
                        expect(response_error["details"].keys).to eq [ "password" ]
                    end
                end

                context "with a short password" do
                    let(:password) { "short12" }

                    it "doesn't create the user" do
                        expect { send_request }.not_to change(User, :count)
                        expect(response_error["details"].keys).to eq [ "password" ]
                    end
                end
            end
        end
    end

    path "/me" do
        get "Logged user" do
            security [ bearer_auth: [] ]
            description "Returns the user the access token belongs to"
            tags "Users"

            response 200, "Success" do
                include_context "with valid token"
                schema raw_object_schema(:user)

                it "responds with the logged user" do
                    send_request
                    expect_object_response(logged_user)
                end
            end

            include_examples "requires authorization"
        end

        patch "Update logged user" do
            security [ bearer_auth: [] ]
            description "Updates the logged user's name, email or password. Changing the password needs " \
                "current_password and revokes every refresh token, so all sessions have to log in again"
            tags "Users"

            parameter name: :profile, in: :body, schema: {
                type: :object,
                properties: {
                    name: { type: :string },
                    email: { type: :string },
                    password: { type: :string, minLength: User::PASSWORD_MIN_LENGTH },
                    current_password: { type: :string, description: "Required when password is sent" }
                }
            }

            let(:profile) { { name: "Nuevo nombre" } }

            response 200, "User updated" do
                include_context "with valid token"
                let(:logged_user) { create :user, password: "password123" }
                schema raw_object_schema(:user)

                it "updates the profile" do
                    send_request
                    expect(logged_user.reload.name).to eq "Nuevo nombre"
                    expect_object_response(logged_user)
                end

                context "when changing the password with the current one" do
                    let(:profile) { { password: "new-password-456", current_password: "password123" } }
                    let!(:refresh_token) { RefreshToken.issue!(logged_user).first }

                    it "changes it and revokes every refresh token" do
                        send_request
                        expect(logged_user.reload.authenticate("new-password-456")).to eq logged_user
                        expect(refresh_token.reload).to be_revoked
                    end
                end

                context "when a user who signed up with Google sets a first password" do
                    let(:logged_user) { create(:user).tap { |u| u.update_column(:password_digest, nil) } }
                    let(:profile) { { password: "new-password-456" } }

                    it "sets it without asking for a current one" do
                        send_request
                        expect(logged_user.reload.authenticate("new-password-456")).to eq logged_user
                    end
                end

                context "when the password doesn't change" do
                    let!(:refresh_token) { RefreshToken.issue!(logged_user).first }

                    it "keeps the sessions" do
                        send_request
                        expect(refresh_token.reload).not_to be_revoked
                    end
                end
            end

            response 422, "Invalid update" do
                include_context "with valid token"
                let(:logged_user) { create :user, password: "password123" }
                schema error_response_schema

                context "when changing the password with a wrong current one" do
                    let(:profile) { { password: "new-password-456", current_password: "wrong-password" } }

                    it "doesn't change it" do
                        send_request
                        expect(response_error["code"]).to eq "invalid_parameter"
                        expect(logged_user.reload.authenticate("password123")).to eq logged_user
                    end
                end

                context "when changing the password without the current one" do
                    let(:profile) { { password: "new-password-456" } }

                    it "doesn't change it" do
                        send_request
                        expect(response_error["code"]).to eq "invalid_parameter"
                        expect(logged_user.reload.authenticate("password123")).to eq logged_user
                    end
                end

                context "with an invalid email" do
                    let(:profile) { { email: "not-an-email" } }

                    it "responds validation failed" do
                        send_request
                        expect(response_error["code"]).to eq "validation_failed"
                    end
                end
            end

            include_examples "requires authorization"
        end
    end
end
