RSpec.shared_examples "requires authorization" do
    response 401, "Unauthorized" do
        schema error_response_schema

        context "without token" do
            let(:Authorization) { "" }

            it "responds missing token" do
                send_request
                expect_error_response("missing_token", "Authorization header is missing")
            end
        end

        context "without the Bearer scheme" do
            let(:Authorization) { access_token_for(create(:user)) }

            it "responds missing token" do
                send_request
                expect_error_response("missing_token", "Authorization header is missing")
            end
        end

        context "with expired token" do
            include_context "with expired token"

            it "responds expired token" do
                send_request
                expect_error_response("expired_token", "Token has expired")
            end
        end

        context "with a token signed with another key" do
            let(:Authorization) { bearer(forged_access_token(create(:user))) }

            it "responds invalid token" do
                send_request
                expect_error_response("invalid_token", "Token is invalid")
            end
        end

        context "with unknown token" do
            let(:Authorization) { "Bearer not-a-real-token-1" }

            it "responds invalid token" do
                send_request
                expect_error_response("invalid_token", "Token is invalid")
            end
        end
    end
end
