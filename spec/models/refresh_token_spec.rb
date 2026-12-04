require "rails_helper"

RSpec.describe RefreshToken, type: :model do
    it { is_expected.to belong_to(:user) }
    it { is_expected.to validate_presence_of(:token_digest) }
    it { is_expected.to validate_presence_of(:expires_at) }

    describe "db columns" do
        it { is_expected.to have_db_column(:token_digest).of_type(:string).with_options(null: false) }
        it { is_expected.to have_db_column(:expires_at).of_type(:datetime).with_options(null: false) }
        it { is_expected.to have_db_column(:revoked_at).of_type(:datetime).with_options(null: true) }
    end

    describe ".issue!" do
        let(:user) { create :user }

        it "stores the digest, never the raw token" do
            record, raw_token = described_class.issue!(user)

            expect(record.token_digest).to eq Digest::SHA256.hexdigest(raw_token)
            expect(described_class.where(token_digest: raw_token)).to be_empty
        end

        it "expires after the TTL" do
            freeze_time do
                record, = described_class.issue!(user)
                expect(record.expires_at).to eq RefreshToken::TTL.from_now
            end
        end

        it "can be found by its raw value" do
            record, raw_token = described_class.issue!(user)
            expect(described_class.find_by_raw(raw_token)).to eq record
        end
    end

    describe "#active?" do
        it "is true when not revoked nor expired" do
            expect(build(:refresh_token)).to be_active
        end

        it "is false when expired" do
            expect(build(:refresh_token, expires_at: 1.minute.ago)).not_to be_active
        end

        it "is false when revoked" do
            expect(build(:refresh_token, revoked_at: 1.minute.ago)).not_to be_active
        end
    end

    describe "#revoke!" do
        it "marks it revoked and keeps the first revocation time" do
            token = create(:refresh_token)
            token.revoke!
            first_revocation = token.reload.revoked_at

            travel 1.minute do
                token.revoke!
            end

            expect(token.reload.revoked_at).to eq first_revocation
        end
    end
end
