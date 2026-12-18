require "rails_helper"

# The API stores text as the user typed it and escaping is the client's job when it renders it.
# What the API guarantees is that a browser never runs that text: every response is JSON and is
# declared as JSON, and nosniff stops the browser from guessing it is HTML.
RSpec.describe "Security headers", type: :request do
    let(:user) { create :user }
    let(:headers) { { "Authorization" => bearer(access_token_for(user)) } }
    let(:payload) { "<script>alert(document.cookie)</script>" }
    let!(:movement) { create :movement, user: user, description: payload }

    it "returns stored HTML as JSON text, untouched" do
        get "/movements/#{movement.id}", headers: headers

        expect(response.media_type).to eq "application/json"
        expect(JSON.parse(response.body)["description"]).to eq payload
    end

    it "tells the browser not to sniff the content type" do
        get "/movements/#{movement.id}", headers: headers

        expect(response.headers["X-Content-Type-Options"]).to eq "nosniff"
    end

    it "answers errors as JSON too, even when they echo the input" do
        get "/movements", params: { kind: payload }, headers: headers

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.media_type).to eq "application/json"
        expect(response.headers["X-Content-Type-Options"]).to eq "nosniff"
    end
end
