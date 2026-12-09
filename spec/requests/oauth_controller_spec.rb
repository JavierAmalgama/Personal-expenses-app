require "rails_helper"

# OmniAuth's test mode skips Google, so what Google receives (like its redirect_uri) is untested here.
RSpec.describe OauthController, type: :request do
    let(:verifier_and_challenge) { pkce_pair }
    let(:verifier) { verifier_and_challenge.first }
    let(:challenge) { verifier_and_challenge.last }

    def redeem(code, code_verifier = verifier)
        post "/session/google", params: { code: code, code_verifier: code_verifier }, as: :json
    end

    context "when Google authenticates the user" do
        before { mock_google(google_auth) }

        it "redirects to the app with a one-time code, never with tokens" do
            query = google_login(challenge: challenge)

            expect(response.location).to start_with OmniauthHelpers::APP_REDIRECT
            expect(query.keys).to eq [ "code" ]
            expect(response.location).not_to include "token"
        end

        it "creates the user on the first login and reuses it on the next" do
            expect { google_login(challenge: challenge) }.to change(User, :count).by(1)
            expect { google_login(challenge: challenge) }.not_to change(User, :count)
        end

        it "ends in a session the app can use" do
            code = google_login(challenge: challenge)["code"]
            redeem(code)

            expect(response).to have_http_status(:created)
            get "/me", headers: { "Authorization" => bearer(response_json["access_token"]) }
            expect(response_json["email"]).to eq "javi@gmail.com"
        end

        it "accepts the web app's redirect too" do
            google_login(challenge: challenge, app_redirect: "http://localhost:8083/auth/callback")
            expect(response.location).to start_with "http://localhost:8083/auth/callback?code="
        end
    end

    context "when an account with that email exists" do
        let!(:user) { create :user, email: "javi@gmail.com" }

        it "logs into it when Google verified the email" do
            mock_google(google_auth)
            redeem(google_login(challenge: challenge)["code"])
            expect(AccessToken.user_id!(response_json["access_token"])).to eq user.id
        end

        it "sends the app an error when the user already linked another Google account" do
            create :identity, user: user, uid: "another-google-account"
            mock_google(google_auth)
            expect(google_login(challenge: challenge)).to eq("error" => "oauth_failed")
        end

        it "sends the app an error when the email is not verified" do
            mock_google(google_auth(email_verified: false))
            expect(google_login(challenge: challenge)).to eq("error" => "email_not_verified")
        end
    end

    context "when the login fails on Google's side" do
        it "sends the app access_denied when the user cancels" do
            mock_google(:access_denied)
            expect(google_login(challenge: challenge)).to eq("error" => "access_denied")
        end

        it "sends the app csrf_detected when state does not match" do
            mock_google(:csrf_detected)
            expect(google_login(challenge: challenge)).to eq("error" => "csrf_detected")
        end
    end

    context "when the app starts the login wrong" do
        before { mock_google(google_auth) }

        it "refuses an app_redirect that isn't the app's, without redirecting" do
            google_login(challenge: challenge, app_redirect: "https://evil.example/steal")

            expect(response).to have_http_status(:unprocessable_entity)
            expect(response_error["code"]).to eq "invalid_app_redirect"
        end

        it "refuses a login without PKCE challenge" do
            expect(google_login(challenge: nil)).to eq("error" => "missing_challenge")
        end
    end
end
