require "rails_helper"

RSpec.describe RefreshSession do
    let(:user) { create :user }
    let!(:raw_token) { RefreshToken.issue!(user).last }

    it "locks the token row before checking it, so two concurrent refreshes can't both rotate it" do
        expect(RefreshToken).to receive(:lock).and_call_original
        described_class.call(raw_token)
    end

    it "returns a new pair and revokes the used token" do
        session = described_class.call(raw_token)

        expect(session[:refresh_token]).not_to eq raw_token
        expect(RefreshToken.find_by_raw(raw_token)).to be_revoked
    end
end
