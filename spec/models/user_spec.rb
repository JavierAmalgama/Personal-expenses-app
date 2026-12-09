require "rails_helper"

RSpec.describe User, type: :model do
    it { is_expected.to validate_presence_of :email }
    it { is_expected.to validate_presence_of :name }
    it { is_expected.to have_many(:refresh_tokens).dependent(:delete_all) }
    it { is_expected.to have_secure_password }
    it { is_expected.to have_many(:movements).dependent(:destroy) }
    it { is_expected.to have_many(:categories).dependent(:destroy) }
    it { is_expected.to have_many(:events).dependent(:destroy) }
    it { is_expected.to have_one(:setting).class_name("UserSetting").dependent(:destroy) }

    describe "db columns" do
        it { is_expected.to have_db_column(:id).of_type(:integer).with_options(null: false) }
        it { is_expected.to have_db_column(:name).of_type(:string).with_options(null: false) }
        it { is_expected.to have_db_column(:email).of_type(:string).with_options(null: false) }
    end

    describe "uniqueness validations" do
        let!(:user) { create :user }
        it { is_expected.to validate_uniqueness_of(:email).case_insensitive }
    end

    describe "email format" do
        [ "x", "x@x.", "x.com" ].each do |bad_email|
            context "when email is #{bad_email}" do
                let(:user) { build :user, email: bad_email }    
                it { expect(user).not_to be_valid }
            end
        end
        
        context "when email is valid" do
            let(:user) { build :user, email: "algo@otracosa.algomas" }
            it { expect(user).to be_valid }
        end
    end 


    describe "password" do
        it "is required to sign up with email and password" do
            expect(build(:user, password: nil).valid?(:signup)).to eq false
        end

        it "must have at least #{User::PASSWORD_MIN_LENGTH} characters" do
            expect(build(:user, password: "short12")).not_to be_valid
        end

        it "can't be longer than what bcrypt reads" do
            expect(build(:user, password: "a" * 73)).not_to be_valid
        end

        it "isn't required for a user created through Google" do
            expect(build(:user, password: nil)).to be_valid
        end

        it "isn't required to update a user created before login existed" do
            user = create(:user)
            user.update_column(:password_digest, nil)
            expect(User.find(user.id).update(name: "Otro")).to eq true
        end
    end

    describe ".authenticate" do
        let!(:user) { create :user, email: "javi@test.com", password: "password123" }

        it "runs bcrypt for an unknown email too, so timing doesn't reveal which emails exist" do
            expect(BCrypt::Password).to receive(:create).and_call_original
            User.authenticate("nadie@test.com", "password123")
        end

        it "returns the user with the right password, ignoring email case" do
            expect(User.authenticate("JAVI@test.com", "password123")).to eq user
        end

        it "fails with the wrong password" do
            expect(User.authenticate("javi@test.com", "nope-nope")).to be_falsey
        end

        it "returns nil for an unknown email" do
            expect(User.authenticate("nadie@test.com", "password123")).to be_nil
        end

        it "fails for a user without password" do
            user.update_column(:password_digest, nil)
            expect(User.authenticate("javi@test.com", "password123")).to be_falsey
        end
    end
end
