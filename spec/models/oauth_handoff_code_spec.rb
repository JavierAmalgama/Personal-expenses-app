require "rails_helper"

RSpec.describe OauthHandoffCode, type: :model do
    let(:user) { create :user }
    let(:verifier) { "a-verifier-only-the-app-knows-0123456789abcdefgh" }
    let(:challenge) { described_class.challenge_for(verifier) }

    it { is_expected.to belong_to(:user) }

    describe ".challenge_for" do
        # RFC 7636, appendix B.
        it "is PKCE S256" do
            expect(described_class.challenge_for("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"))
                .to eq "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        end
    end

    describe ".issue!" do
        it "stores the digest, never the raw code, and lasts #{OauthHandoffCode::TTL.inspect}" do
            freeze_time do
                record, raw_code = described_class.issue!(user, challenge)
                expect(record.token_digest).to eq Digest::SHA256.hexdigest(raw_code)
                expect(record.expires_at).to eq OauthHandoffCode::TTL.from_now
            end
        end
    end

    describe ".redeem!" do
        let!(:raw_code) { described_class.issue!(user, challenge).last }

        it "returns the user with the right verifier" do
            expect(described_class.redeem!(raw_code, verifier)).to eq user
        end

        it "works only once" do
            described_class.redeem!(raw_code, verifier)
            expect { described_class.redeem!(raw_code, verifier) }.to raise_error(UnauthorizedError)
        end

        it "rejects a wrong verifier and burns the code" do
            expect { described_class.redeem!(raw_code, "someone-else") }.to raise_error(UnauthorizedError)
            expect { described_class.redeem!(raw_code, verifier) }.to raise_error(UnauthorizedError)
        end

        it "rejects an expired code" do
            travel_to (OauthHandoffCode::TTL + 1.second).from_now do
                expect { described_class.redeem!(raw_code, verifier) }.to raise_error(UnauthorizedError)
            end
        end

        it "rejects an unknown code" do
            expect { described_class.redeem!("nope", verifier) }
                .to raise_error(UnauthorizedError) { |e| expect(e.code).to eq :invalid_oauth_code }
        end
    end
end
