require "rails_helper"

RSpec.describe "Signup to the monthly list", type: :request do
    let(:credentials) { { email: "javi@example.com", password: "una-clave-segura" } }

    it "lets a new user log in, record an expense and find it in its month" do
        user = sign_up(name: "Javi", **credentials)
        expect(user).to include("email" => "javi@example.com")

        session = log_in(**credentials)
        expect(session["user"]).to include("id" => user["id"])

        created = api_post("/movements", params: {
            kind: "expense", date: "2026-11-14", description: "Verdulería", amount: 8500, currency: "ARS"
        })
        expect(response).to have_http_status(:created)

        november = api_get("/movements", params: { month: "2026-11" })
        expect(response).to have_http_status(:ok)
        expect(november).to contain_exactly(include(
            "id" => created["id"], "kind" => "expense", "description" => "Verdulería",
            "amount" => "8500.00", "net_amount" => "8500.00"
        ))

        expect(api_get("/movements", params: { month: "2026-12" })).to be_empty
    end

    it "only lists the movements of the user who logged in" do
        sign_up(name: "Otra", email: "otra@example.com", password: "otra-clave-segura")
        log_in(email: "otra@example.com", password: "otra-clave-segura")
        api_post("/movements", params: { kind: "expense", date: "2026-11-10", description: "Ajeno", amount: 100, currency: "ARS" })

        sign_up(name: "Javi", **credentials)
        log_in(**credentials)

        expect(api_get("/movements", params: { month: "2026-11" })).to be_empty
    end

    it "refuses the listing to a client that never logged in" do
        get "/movements", params: { month: "2026-11" }

        expect(response).to have_http_status(:unauthorized)
    end
end
