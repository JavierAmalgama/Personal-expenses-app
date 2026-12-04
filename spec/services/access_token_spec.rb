require "rails_helper"

RSpec.describe AccessToken do
    let(:user) { create :user }

    def expect_unauthorized(token, code)
        expect { described_class.user_id!(token) }.to raise_error(UnauthorizedError) { |e| expect(e.code).to eq code }
    end

    it "decodes the user it was issued for" do
        token, = described_class.encode(user)
        expect(described_class.user_id!(token)).to eq user.id
    end

    it "returns when it expires" do
        freeze_time do
            _, expires_at = described_class.encode(user)
            expect(expires_at).to eq AccessToken::TTL.from_now
        end
    end

    it "expires after the TTL" do
        token, = described_class.encode(user)

        travel_to (AccessToken::TTL + 1.second).from_now do
            expect_unauthorized(token, :expired_token)
        end
    end

    it "rejects a token signed with another key" do
        expect_unauthorized(forged_access_token(user), :invalid_token)
    end

    it "rejects a token without the HS256 algorithm" do
        unsigned = JWT.encode({ sub: user.id, exp: 10.minutes.from_now.to_i }, nil, "none")
        expect_unauthorized(unsigned, :invalid_token)
    end

    it "rejects a token without subject" do
        token = JWT.encode({ exp: 10.minutes.from_now.to_i }, described_class.secret, AccessToken::ALGORITHM)
        expect_unauthorized(token, :invalid_token)
    end

    it "rejects garbage" do
        expect_unauthorized("not-a-jwt", :invalid_token)
    end
end
