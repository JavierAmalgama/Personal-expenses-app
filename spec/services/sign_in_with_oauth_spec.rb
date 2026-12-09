require "rails_helper"

RSpec.describe SignInWithOauth do
    include OmniauthHelpers

    context "when the identity is already linked" do
        let!(:identity) { create :identity, uid: "google-uid-1" }

        it "returns its user even if the Google email changed" do
            expect(described_class.call(google_auth(email: "nuevo@gmail.com"))).to eq identity.user
        end
    end

    context "when a user has that email" do
        let!(:user) { create :user, email: "Javi@gmail.com" }

        it "links the identity when Google verified the email" do
            expect { expect(described_class.call(google_auth)).to eq user }.not_to change(User, :count)
            expect(user.identities.sole).to have_attributes(provider: "google_oauth2", uid: "google-uid-1")
        end

        it "keeps the user's password working" do
            described_class.call(google_auth)
            expect(User.authenticate("javi@gmail.com", "password123")).to eq user
        end

        it "refuses to link an unverified email" do
            expect { described_class.call(google_auth(email_verified: false)) }
                .to raise_error(ApiError) { |e| expect(e.code).to eq :email_not_verified }
            expect(Identity.count).to eq 0
        end
    end

    context "when nobody has that email" do
        it "creates a user without password, linked to the identity" do
            user = described_class.call(google_auth)

            expect(user).to have_attributes(name: "Javi", email: "javi@gmail.com", password_digest: nil)
            expect(user.identities.sole.uid).to eq "google-uid-1"
        end

        it "refuses an email Google has not verified, so nobody can squat someone else's address" do
            expect { described_class.call(google_auth(email_verified: false)) }
                .to raise_error(ApiError) { |e| expect(e.code).to eq :email_not_verified }
            expect(User.count).to eq 0
        end

        it "names the user after the email when Google sends no name" do
            expect(described_class.call(google_auth(name: nil)).name).to eq "javi"
        end
    end
end
