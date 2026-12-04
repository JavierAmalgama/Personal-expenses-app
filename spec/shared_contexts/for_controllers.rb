RSpec.shared_context "with valid token" do
    let(:logged_user) { create :user }
    let(:Authorization) { bearer(access_token_for(logged_user)) }
end

RSpec.shared_context "with expired token" do
    let(:logged_user) { create :user }
    let(:Authorization) { bearer(travel_to((AccessToken::TTL + 1.minute).ago) { access_token_for(logged_user) }) }
end
