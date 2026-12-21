require "rails_helper"

RSpec.describe Movement, type: :model do
    it { is_expected.to belong_to(:user) }
    it { is_expected.to belong_to(:category).optional }
    it { is_expected.to belong_to(:event).optional }
    it { is_expected.to validate_presence_of(:date) }
    it { is_expected.to validate_presence_of(:description) }
    it { is_expected.to validate_presence_of(:amount) }
    it { is_expected.to validate_numericality_of(:amount).is_greater_than(0) }

    describe "db columns" do
        it { is_expected.to have_db_column(:user_id).of_type(:integer).with_options(null: false) }
        it { is_expected.to have_db_column(:type).of_type(:string).with_options(null: false) }
        it { is_expected.not_to have_db_column(:kind) }
        it { is_expected.to have_db_column(:reimbursed_amount).of_type(:decimal).with_options(null: false, default: "0.0", precision: 12, scale: 2) }
        it { is_expected.to have_db_column(:date).of_type(:date).with_options(null: false) }
        it { is_expected.to have_db_column(:description).of_type(:string).with_options(null: false) }
        it { is_expected.to have_db_column(:amount).of_type(:decimal).with_options(null: false, precision: 12, scale: 2) }
        it { is_expected.to have_db_column(:currency).of_type(:enum).with_options(null: false, default: "ARS") }
        it { is_expected.to have_db_column(:category_id).of_type(:integer) }
        it { is_expected.to have_db_column(:event_id).of_type(:integer) }
        it { is_expected.not_to have_db_column(:category) }
        it { is_expected.not_to have_db_column(:subcategory) }
        it { is_expected.to have_db_column(:payment_method).of_type(:enum) }
        it { is_expected.to have_db_column(:credit_card).of_type(:enum) }
        it { is_expected.to have_db_column(:beneficiary).of_type(:string) }
        it { is_expected.to have_db_column(:notes).of_type(:text) }
        it { is_expected.to have_db_column(:shared).of_type(:boolean).with_options(null: false, default: false) }
        it { is_expected.to have_db_column(:offset_data).of_type(:jsonb) }
    end

    describe "db enums" do
        let(:movement) { create :movement }

        # update_column skips the model validations, so only the Postgres enum type stands in the way.
        {
            currency: "EUR",
            payment_method: "bitcoin",
            credit_card: "mastercard"
        }.each do |column, value|
            it "rejects #{value} as #{column} at the database level" do
                expect { movement.update_column(column, value) }
                    .to raise_error(ActiveRecord::StatementInvalid, /invalid input value for enum/)
            end
        end
    end

    describe "STI" do
        it { expect(build :movement, kind: "income").to be_an(Income).and be_valid }
        it { expect(build :movement, kind: "expense").to be_an(Expense).and be_valid }
        it { expect(Expense.new.kind).to eq "expense" }
        it { expect(Income.new.kind).to eq "income" }
        it { expect(Movement.class_for_kind("income")).to eq Income }
        it { expect(Movement.class_for_kind("transfer")).to be_nil }

        it "can't be saved as the base class" do
            movement = build :movement, :without_category, kind: "other"
            expect(movement).to be_instance_of(Movement)
            expect(movement).to be_invalid
            expect(movement.errors[:kind]).to include("must be one of: income, expense")
        end

        it "loads each row as its subclass" do
            expense = create :expense
            income = create :income
            expect(Movement.find(expense.id)).to be_an(Expense)
            expect(Movement.find(income.id)).to be_an(Income)
        end
    end

    describe "payment_method" do
        it { expect(build :movement, payment_method: nil).to be_valid }
        it { expect(build :movement, payment_method: "credit_card", credit_card: "visa").to be_valid }
        it { expect(build :movement, payment_method: "bitcoin").to be_invalid }
    end

    describe "credit_card" do
        context "when paid with credit card" do
            [ "visa", "amex", "mercado_pago", "other" ].each do |card|
                it { expect(build :movement, payment_method: "credit_card", credit_card: card).to be_valid }
            end
            it { expect(build :movement, payment_method: "credit_card", credit_card: nil).to be_invalid }
            it { expect(build :movement, payment_method: "credit_card", credit_card: "mastercard").to be_invalid }
        end

        context "when not paid with credit card" do
            it { expect(build :movement, payment_method: "cash", credit_card: nil).to be_valid }
            it { expect(build :movement, payment_method: "cash", credit_card: "visa").to be_invalid }
            it { expect(build :movement, payment_method: nil, credit_card: "visa").to be_invalid }
        end
    end

    describe "currency" do
        it { is_expected.to validate_inclusion_of(:currency).in_array(Movement::SUPPORTED_CURRENCIES).with_message("must be one of: ARS, USD") }

        [ "ars", "AR", "ARSS", "EUR", "" ].each do |bad_currency|
            context "when currency is '#{bad_currency}'" do
                it { expect(build :movement, currency: bad_currency).to be_invalid }
            end
        end

        context "when currency is USD" do
            it { expect(build :movement, currency: "USD").to be_valid }
        end
    end

    describe "category" do
        let(:user) { create :user }

        it { expect(build :movement, :without_category).to be_valid }
        it { expect(build :movement, user: user, category: create(:category, user: user)).to be_valid }
        it { expect(build :movement, user: user, category: create(:category)).to be_invalid }
        it { expect(build :movement, user: user, category: create(:category, user: user, kind: "income")).to be_invalid }
    end

    describe "event" do
        let(:user) { create :user }

        it { expect(build :movement, user: user, event: create(:event, user: user)).to be_valid }
        it { expect(build :movement, user: user, event: create(:event)).to be_invalid }
    end

    describe "scopes" do
        let(:user) { create :user }
        let(:housing) { create :category, user: user, name: "Vivienda" }
        let(:rent) { create :category, user: user, name: "Alquiler", parent: housing }
        let!(:october_expense) { create :movement, user: user, date: Date.new(2026, 10, 31), category: rent }
        let!(:october_income) { create :movement, :income, user: user, date: Date.new(2026, 10, 1) }
        let!(:september_expense) { create :movement, user: user, date: Date.new(2026, 9, 30) }

        it "filters by month" do
            expect(Movement.in_month(Date.new(2026, 10, 15))).to contain_exactly(october_expense, october_income)
        end

        it "filters by category" do
            expect(Movement.with_category(rent.id)).to contain_exactly(october_expense)
        end

        it "includes the subcategories when filtering by a root category" do
            housing_expense = create :movement, user: user, category: housing
            expect(Movement.with_category(housing.id)).to contain_exactly(october_expense, housing_expense)
        end

        it "filters by kind" do
            expect(Movement.of_kind("income")).to contain_exactly(october_income)
        end

        describe ".matching_description" do
            let!(:groceries) { create :movement, user: user, description: "Supermercado Día" }
            let!(:discount) { create :movement, user: user, description: "Descuento 50% off" }

            it "matches part of the description ignoring case" do
                expect(Movement.matching_description("SUPER")).to contain_exactly(groceries)
            end

            it "matches % literally instead of as a wildcard" do
                expect(Movement.matching_description("50%")).to contain_exactly(discount)
                expect(Movement.matching_description("%")).to contain_exactly(discount)
            end

            it "escapes the quote so the text stays inside the string literal" do
                sql = Movement.matching_description("') OR 1=1 --").to_sql
                expect(sql).to include("ILIKE '%'') OR 1=1 --%'")
            end
        end
    end
end
