require "rails_helper"

RSpec.describe Income, type: :model do
    it { expect(described_class.superclass).to eq Movement }

    describe "offset_data" do
        let(:user) { create :user }
        let(:expense) { create :expense, user: user, amount: 10_000 }
        let(:offset_data) { { target_type: "movement", target_id: expense.id, amount: "4000" } }

        def reimbursement(**attributes)
            build :income, :without_category, user: user, amount: 4000, offset_data: offset_data, **attributes
        end

        it { expect(reimbursement).to be_valid }
        it { expect(build :income, offset_data: nil).to be_valid }

        it "normalizes the target id and amount" do
            movement = reimbursement
            movement.offset_data = { "target_type" => "movement", "target_id" => expense.id.to_s, "amount" => 4000, "extra" => 1 }
            expect(movement.offset_data).to eq("target_type" => "movement", "target_id" => expense.id, "amount" => "4000.00")
        end

        it "can offset an event or an expense category" do
            expect(reimbursement(offset_data: { target_type: "event", target_id: create(:event, user: user).id, amount: 100 })).to be_valid
            expect(reimbursement(offset_data: { target_type: "category", target_id: create(:category, user: user).id, amount: 100 })).to be_valid
        end

        {
            "must be an object" => { offset_data: "movement" },
            "target_type must be one of: movement, event, category" => { offset_data: { target_type: "user", target_id: 1, amount: 1 } },
            "target_id must be an integer" => { offset_data: { target_type: "movement", target_id: "abc", amount: 1 } },
            "amount must be a number greater than 0" => { offset_data: { target_type: "movement", target_id: 1, amount: -1 } },
            "amount can't exceed the movement amount" => { amount: 100 }
        }.each do |message, attributes|
            it "is invalid when #{message}" do
                movement = reimbursement(**attributes)
                expect(movement).to be_invalid
                expect(movement.errors[:offset_data]).to include(message)
            end
        end

        it "still checks the target when another attribute is invalid" do
            movement = reimbursement(description: nil, offset_data: { target_type: "movement", target_id: create(:expense).id, amount: 1 })
            expect(movement).to be_invalid
            expect(movement.errors[:offset_data]).to include("target must be an expense of the same user")
        end

        it "doesn't raise without a user" do
            expect(reimbursement(user: nil)).to be_invalid
        end

        context "when the target isn't an expense of the same user" do
            it "is invalid for a movement of another user" do
                movement = reimbursement(offset_data: { target_type: "movement", target_id: create(:expense).id, amount: 1 })
                expect(movement).to be_invalid
                expect(movement.errors[:offset_data]).to include("target must be an expense of the same user")
            end

            it "is invalid for an income movement" do
                income = create :income, :without_category, user: user
                movement = reimbursement(offset_data: { target_type: "movement", target_id: income.id, amount: 1 })
                expect(movement).to be_invalid
                expect(movement.errors[:offset_data]).to include("target must be an expense of the same user")
            end

            it "is invalid for an income category" do
                category = create :category, user: user, kind: "income"
                movement = reimbursement(offset_data: { target_type: "category", target_id: category.id, amount: 1 })
                expect(movement).to be_invalid
            end
        end

        describe ".offsetting and .offset_total" do
            let!(:first) { create :movement, :reimbursement, user: user, offset_target: expense, amount: 1500 }
            let!(:second) { create :movement, :reimbursement, user: user, offset_target: expense, amount: 2500.5 }
            let!(:other) { create :movement, :reimbursement, user: user, amount: 999 }

            it "finds the reimbursements of a target with the @> operator" do
                expect(Income.offsetting("movement", expense.id)).to contain_exactly(first, second)
            end

            it "adds up the reimbursed amount from the json" do
                expect(Income.offset_total("movement", expense.id)).to eq BigDecimal("4000.50")
            end
        end
    end

    describe "rules against the reimbursed expense" do
        let(:user) { create :user }
        let(:expense) { create :expense, user: user, amount: 10_000 }

        def reimbursement(amount, **attributes)
            build :income, :without_category, user: user, amount: amount,
                offset_data: { target_type: "movement", target_id: expense.id, amount: amount }, **attributes
        end

        it "can't go over what's left to reimburse" do
            create :movement, :reimbursement, user: user, offset_target: expense, amount: 7000
            movement = reimbursement(4000)
            expect(movement).to be_invalid
            expect(movement.errors[:offset_data]).to include("amount exceeds what is left to reimburse on the expense (3000.00)")
            expect(reimbursement(3000)).to be_valid
        end

        it "can't go over the total when an existing reimbursement is edited" do
            existing = create :movement, :reimbursement, user: user, offset_target: expense, amount: 7000
            expect { existing.update!(amount: 12_000) }.to raise_error(ActiveRecord::RecordInvalid, /exceeds what is left/)
            expect(expense.reload.reimbursed_amount).to eq 7000
        end

        it "doesn't count itself when it's edited" do
            existing = create :movement, :reimbursement, user: user, offset_target: expense, amount: 7000
            existing.update!(amount: 10_000)
            expect(expense.reload.reimbursed_amount).to eq 10_000
        end

        it "must use the expense currency" do
            movement = reimbursement(100, currency: "USD")
            expect(movement).to be_invalid
            expect(movement.errors[:currency]).to include("must match the reimbursed expense (ARS)")
        end

        it "locks the expense row while validating" do
            relation = Expense.lock
            expect(Expense).to receive(:lock).and_return(relation)
            reimbursement(100).valid?
        end
    end

    describe "keeping the expense's reimbursed_amount in sync" do
        let(:user) { create :user }
        let(:expense) { create :expense, user: user, amount: 10_000 }
        let(:other_expense) { create :expense, user: user, amount: 10_000 }
        let!(:reimbursement) { create :movement, :reimbursement, user: user, offset_target: expense, amount: 3000 }

        it "adds the reimbursement when it's created" do
            expect(expense.reload.reimbursed_amount).to eq 3000
        end

        it "updates it when the amount changes" do
            reimbursement.update!(amount: 2000, offset_data: { target_type: "movement", target_id: expense.id, amount: 2000 })
            expect(expense.reload.reimbursed_amount).to eq 2000
        end

        it "moves it when the reimbursement points to another expense" do
            reimbursement.update!(offset_data: { target_type: "movement", target_id: other_expense.id, amount: 3000 })
            expect(expense.reload.reimbursed_amount).to eq 0
            expect(other_expense.reload.reimbursed_amount).to eq 3000
        end

        it "subtracts it when the reimbursement is destroyed" do
            reimbursement.destroy!
            expect(expense.reload.reimbursed_amount).to eq 0
        end

        it "follows the new amount when a full reimbursement is edited" do
            reimbursement.update!(amount: 5000)
            expect(reimbursement.reload.offset_data["amount"]).to eq "5000.00"
            expect(expense.reload.reimbursed_amount).to eq 5000
        end

        it "keeps a partial offset when the income amount is raised" do
            partial = create :income, :without_category, user: user, amount: 2000,
                offset_data: { target_type: "movement", target_id: expense.id, amount: 1000 }
            partial.update!(amount: 2500)
            expect(partial.reload.offset_data["amount"]).to eq "1000.00"
            expect(expense.reload.reimbursed_amount).to eq 4000
        end

        it "rolls back the destroy when the expense can't be updated" do
            allow_any_instance_of(Expense).to receive(:recalculate_reimbursed_amount!).and_raise(ActiveRecord::RecordInvalid)
            expect { reimbursement.destroy! }.to raise_error(ActiveRecord::RecordInvalid)
            expect(Income.exists?(reimbursement.id)).to be true
        end
    end

    describe "becoming an expense" do
        let(:expense) { create :expense, amount: 10_000 }
        let(:reimbursement) { create :movement, :reimbursement, user: expense.user, offset_target: expense, amount: 3000 }

        it "is rejected for a reimbursement, so the expense's total doesn't go stale" do
            converted = reimbursement.becomes!(Expense)
            converted.offset_data = nil
            converted.category = nil
            expect(converted.save).to be false
            expect(converted.errors[:kind]).to include("can't change while the income reimburses an expense")
            expect(expense.reload.reimbursed_amount).to eq 3000
        end

        it "is allowed for a plain income" do
            converted = create(:income, :without_category).becomes!(Expense)
            expect(converted).to be_valid
        end
    end
end
