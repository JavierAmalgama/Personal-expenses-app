require "swagger_helper"

RSpec.describe SessionsController, type: :request do
    let!(:user) { create :user, email: "javi@test.com", password: "password123" }

    def issue_refresh_token(for_user = user, **attributes)
        record, raw_token = RefreshToken.issue!(for_user)
        record.update!(attributes) if attributes.any?
        raw_token
    end

    path "/session" do
        post "Log in" do
            description "Exchanges email and password for an access token (#{AccessToken::TTL.inspect}) " \
                "and a refresh token (#{RefreshToken::TTL.inspect})"
            tags "Session"

            parameter name: :credentials, in: :body, schema: {
                type: :object,
                properties: { email: { type: :string }, password: { type: :string } },
                required: %i[email password]
            }

            let(:credentials) { { email: "javi@test.com", password: "password123" } }

            response 201, "Logged in" do
                schema raw_object_schema(:session)

                it "returns an access token for the user" do
                    send_request
                    expect(AccessToken.user_id!(response_json["access_token"])).to eq user.id
                    expect(response_json["user"]).to eq user.serialize.as_json
                end

                it "stores a refresh token for the user" do
                    expect { send_request }.to change(user.refresh_tokens, :count).by(1)
                    expect(RefreshToken.find_by_raw(response_json["refresh_token"]).user).to eq user
                end

                it "gives an access token that opens protected endpoints" do
                    send_request
                    get "/movements", headers: { "Authorization" => bearer(response_json["access_token"]) }
                    expect(response).to have_http_status(:ok)
                end
            end

            response 401, "Wrong credentials" do
                schema error_response_schema

                context "with the wrong password" do
                    let(:credentials) { { email: "javi@test.com", password: "wrong-password" } }

                    it "responds invalid credentials" do
                        expect { send_request }.not_to change(RefreshToken, :count)
                        expect_error_response("invalid_credentials", "Email or password is incorrect")
                    end
                end

                context "with an unknown email" do
                    let(:credentials) { { email: "nadie@test.com", password: "password123" } }

                    it "responds invalid credentials" do
                        send_request
                        expect_error_response("invalid_credentials", "Email or password is incorrect")
                    end
                end
            end

            response 400, "Missing parameter" do
                schema error_response_schema

                let(:credentials) { { email: "javi@test.com" } }

                it "responds parameter missing" do
                    send_request
                    expect(response_error["code"]).to eq "parameter_missing"
                end
            end
        end

        delete "Log out" do
            description "Revokes the given refresh token. Holding it is enough, no access token needed: " \
                "the access token stays valid until it expires"
            tags "Session"

            parameter name: :body, in: :body, schema: {
                type: :object,
                properties: { refresh_token: { type: :string } },
                required: %i[refresh_token]
            }

            let(:raw_refresh_token) { issue_refresh_token }
            let(:body) { { refresh_token: raw_refresh_token } }

            response 204, "Logged out" do
                it "revokes the refresh token, so it can't be used anymore" do
                    send_request
                    expect_no_content_response
                    expect(RefreshToken.find_by_raw(raw_refresh_token)).to be_revoked

                    post "/session/refresh", params: { refresh_token: raw_refresh_token }, as: :json
                    expect(response).to have_http_status(:unauthorized)
                end

                context "when the access token already expired" do
                    include_context "with expired token"

                    it "still revokes the refresh token" do
                        send_request
                        expect_no_content_response
                        expect(RefreshToken.find_by_raw(raw_refresh_token)).to be_revoked
                    end
                end

                context "with an unknown refresh token" do
                    let(:raw_refresh_token) { "not-a-real-refresh-token" }

                    it "responds no content" do
                        send_request
                        expect_no_content_response
                    end
                end
            end
        end
    end

    path "/session/google" do
        post "Log in with Google" do
            description "Second half of the Google login. GET /auth/google_oauth2?app_redirect=…&challenge=… " \
                "ends in a redirect to the app with a one-time code (#{OauthHandoffCode::TTL.inspect}); " \
                "this trades it, plus the PKCE verifier, for the same session as POST /session"
            tags "Session"

            parameter name: :body, in: :body, schema: {
                type: :object,
                properties: { code: { type: :string }, code_verifier: { type: :string } },
                required: %i[code code_verifier]
            }

            let(:code_verifier) { "a-verifier-only-the-app-knows-0123456789abcdefgh" }
            let(:raw_code) { OauthHandoffCode.issue!(user, OauthHandoffCode.challenge_for(code_verifier)).last }
            let(:body) { { code: raw_code, code_verifier: code_verifier } }

            response 201, "Logged in" do
                schema raw_object_schema(:session)

                it "returns a session for the user" do
                    send_request
                    expect(AccessToken.user_id!(response_json["access_token"])).to eq user.id
                    expect(RefreshToken.find_by_raw(response_json["refresh_token"]).user).to eq user
                end
            end

            response 401, "Invalid code" do
                schema error_response_schema

                shared_examples "rejected code" do
                    it "responds invalid oauth code without issuing tokens" do
                        body
                        expect { send_request }.not_to change(RefreshToken, :count)
                        expect_error_response("invalid_oauth_code", "OAuth code is invalid, expired or already used")
                    end
                end

                context "with another verifier" do
                    let(:body) { { code: raw_code, code_verifier: "not-the-app" } }
                    include_examples "rejected code"
                end

                context "when it was already used" do
                    before { OauthHandoffCode.redeem!(raw_code, code_verifier) }
                    include_examples "rejected code"
                end

                context "when it expired" do
                    before { OauthHandoffCode.find_by_raw(raw_code).update!(expires_at: 1.second.ago) }
                    include_examples "rejected code"
                end
            end

            response 400, "Missing parameter" do
                schema error_response_schema

                let(:body) { { code: "x" } }

                it "responds parameter missing" do
                    send_request
                    expect(response_error["code"]).to eq "parameter_missing"
                end
            end
        end
    end

    path "/session/refresh" do
        post "Refresh the session" do
            description "Exchanges a refresh token for a new pair. The given refresh token is rotated: " \
                "it stops working, and using it again revokes every session of the user"
            tags "Session"

            parameter name: :body, in: :body, schema: {
                type: :object,
                properties: { refresh_token: { type: :string } },
                required: %i[refresh_token]
            }

            let(:raw_refresh_token) { issue_refresh_token }
            let(:body) { { refresh_token: raw_refresh_token } }

            response 200, "New session" do
                schema raw_object_schema(:session)

                it "returns a new access token and a different refresh token" do
                    send_request
                    expect(AccessToken.user_id!(response_json["access_token"])).to eq user.id
                    expect(response_json["refresh_token"]).not_to eq raw_refresh_token
                end

                it "rotates: the used refresh token is revoked" do
                    send_request
                    expect(RefreshToken.find_by_raw(raw_refresh_token)).to be_revoked
                    expect(RefreshToken.find_by_raw(response_json["refresh_token"])).to be_active
                end

                it "works after the access token expired" do
                    travel_to (AccessToken::TTL + 1.hour).from_now do
                        send_request
                        expect(response).to have_http_status(:ok)
                    end
                end
            end

            response 401, "Invalid refresh token" do
                schema error_response_schema

                shared_examples "rejected refresh" do
                    it "responds invalid refresh token without issuing tokens" do
                        raw_refresh_token
                        expect { send_request }.not_to change(RefreshToken, :count)
                        expect_error_response("invalid_refresh_token", "Refresh token is invalid, expired or revoked")
                    end
                end

                context "when it expired" do
                    let(:raw_refresh_token) { issue_refresh_token(expires_at: 1.minute.ago) }
                    include_examples "rejected refresh"
                end

                context "when it was revoked" do
                    let(:raw_refresh_token) { issue_refresh_token(revoked_at: 1.minute.ago) }
                    include_examples "rejected refresh"
                end

                context "when it doesn't exist" do
                    let(:raw_refresh_token) { "not-a-real-refresh-token" }
                    include_examples "rejected refresh"
                end

                context "when it isn't a string" do
                    let(:raw_refresh_token) { 123 }
                    include_examples "rejected refresh"
                end

                context "when it is reused after a rotation" do
                    it "revokes every session of the user" do
                        other_device_token = issue_refresh_token
                        stranger_token = issue_refresh_token(create(:user))

                        send_request
                        rotated_token = response_json["refresh_token"]

                        send_request
                        expect_error_response("invalid_refresh_token", "Refresh token is invalid, expired or revoked")

                        expect(RefreshToken.find_by_raw(rotated_token)).to be_revoked
                        expect(RefreshToken.find_by_raw(other_device_token)).to be_revoked
                        expect(RefreshToken.find_by_raw(stranger_token)).to be_active
                    end
                end
            end

            response 400, "Missing parameter" do
                schema error_response_schema

                let(:body) { {} }

                it "responds parameter missing" do
                    send_request
                    expect(response_error["code"]).to eq "parameter_missing"
                end
            end
        end
    end
end
