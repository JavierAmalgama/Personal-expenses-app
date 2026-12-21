require "rails_helper"

RSpec.describe "Security headers", type: :request do
    let(:user) { create :user }
    let(:headers) { { "Authorization" => bearer(access_token_for(user)) } }
    let(:payload) { "<script>alert(document.cookie)</script>" }
    let!(:movement) { create :movement, user: user, description: payload }

    it "returns stored HTML as JSON text, untouched, and tells the browser not to sniff the type" do
        get "/movements/#{movement.id}", headers: headers

        expect(response.media_type).to eq "application/json"
        expect(response.headers["X-Content-Type-Options"]).to eq "nosniff"
        expect(response_json["description"]).to eq payload
    end

    it "answers errors as JSON too, even when they echo the input" do
        get "/movements", params: { kind: payload }, headers: headers

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.media_type).to eq "application/json"
        expect(response.headers["X-Content-Type-Options"]).to eq "nosniff"
    end
end
