require "rails_helper"

RSpec.describe Expense, type: :model do
    it { expect(described_class.superclass).to eq Movement }

    it "can't carry offset_data" do
        expense = build :expense, offset_data: { target_type: "movement", target_id: 1, amount: 1 }
        expect(expense).to be_invalid
        expect(expense.errors[:offset_data]).to include("is only allowed on income movements")
    end

    describe "#recalculate_reimbursed_amount!" do
        let(:expense) { create :expense, amount: 10_000 }

        it "stores the total of its reimbursements" do
            create :movement, :reimbursement, user: expense.user, offset_target: expense, amount: 1000
            create :movement, :reimbursement, user: expense.user, offset_target: expense, amount: 500.25
            expense.update_column(:reimbursed_amount, 0)

            expense.recalculate_reimbursed_amount!

            expect(expense.reload.reimbursed_amount).to eq BigDecimal("1500.25")
        end
    end

    describe "#net_amount" do
        let(:expense) { build :expense, amount: 10_000, reimbursed_amount: reimbursed, shared: shared }

        [
            [ false, 0, "10000" ],
            [ false, 4000, "6000" ],
            [ true, 0, "5000" ],
            [ true, 4000, "3000" ]
        ].each do |shared_flag, reimbursed_total, net|
            context "when shared is #{shared_flag} and #{reimbursed_total} was reimbursed" do
                let(:shared) { shared_flag }
                let(:reimbursed) { reimbursed_total }

                it "is #{net}" do
                    expect(expense.net_amount).to eq BigDecimal(net)
                end
            end
        end
    end

    describe "edits after being reimbursed" do
        let(:expense) { create :expense, amount: 10_000, currency: "ARS" }

        before { create :movement, :reimbursement, user: expense.user, offset_target: expense, amount: 6000 }

        it "can't lower the amount below what was reimbursed" do
            expense.reload.amount = 5000
            expect(expense).to be_invalid
            expect(expense.errors[:amount]).to include("can't be lower than what was already reimbursed (6000.00)")
        end

        it "can lower it down to the reimbursed total" do
            expect(expense.reload.update(amount: 6000)).to be true
        end

        it "locks its row while checking" do
            expense.reload.amount = 7000
            relation = Expense.lock
            expect(Expense).to receive(:lock).and_return(relation)
            expense.valid?
        end

        it "can't change currency" do
            expense.reload.currency = "USD"
            expect(expense).to be_invalid
            expect(expense.errors[:currency]).to include("can't change while the expense has reimbursements")
        end

        it "can't become an income" do
            income = expense.reload.becomes!(Income)
            income.category = nil
            expect(income).to be_invalid
            expect(income.errors[:kind]).to include("can't change while the expense has reimbursements")
        end
    end

    describe "edits without reimbursements" do
        let(:expense) { create :expense, :without_category, amount: 10_000 }

        it { expect(expense.update(amount: 1, currency: "USD")).to be true }
        it { expect(expense.becomes!(Income)).to be_valid }
    end

    describe "destroying a reimbursed expense" do
        let(:user) { create :user }
        let(:expense) { create :expense, user: user, amount: 10_000 }
        let!(:first) { create :movement, :reimbursement, user: user, offset_target: expense, amount: 3000 }
        let!(:second) { create :movement, :reimbursement, user: user, offset_target: expense, amount: 2000 }
        let!(:unrelated) { create :movement, :reimbursement, user: user, amount: 500 }
        let!(:plain_income) { create :income, user: user }

        it "destroys its reimbursements too" do
            expect { expense.destroy! }.to change(Income, :count).by(-2)
            expect(Income.exists?(first.id)).to be false
            expect(Income.exists?(second.id)).to be false
        end

        it "leaves other incomes alone" do
            expense.destroy!
            expect(Income.exists?(unrelated.id)).to be true
            expect(Income.exists?(plain_income.id)).to be true
        end

        it "keeps the reimbursements when the expense can't be destroyed" do
            allow_any_instance_of(Expense).to receive(:destroy_row).and_raise(ActiveRecord::StatementInvalid)
            expect { expense.destroy! }.to raise_error(ActiveRecord::StatementInvalid)
            expect(Expense.exists?(expense.id)).to be true
            expect(Income.exists?(first.id)).to be true
        end

        it "still lets the whole user be destroyed" do
            expect { user.destroy! }.not_to raise_error
            expect(Movement.where(user_id: user.id)).not_to exist
        end
    end
end
