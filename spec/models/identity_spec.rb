require "rails_helper"

RSpec.describe Identity, type: :model do
    subject { build :identity }

    it { is_expected.to belong_to(:user) }
    it { is_expected.to validate_presence_of(:provider) }
    it { is_expected.to validate_presence_of(:uid) }
    it { is_expected.to validate_uniqueness_of(:uid).scoped_to(:provider) }
    it { is_expected.to validate_uniqueness_of(:provider).scoped_to(:user_id) }

    it "lets the same uid exist on another provider" do
        create(:identity, provider: "google_oauth2", uid: "123")
        expect(build(:identity, provider: "github", uid: "123")).to be_valid
    end
end
