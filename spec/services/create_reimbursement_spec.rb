require "rails_helper"

RSpec.describe CreateReimbursement do
    let(:user) { create :user }
    let(:expense) { create :expense, user: user, amount: 10_000, description: "Cena" }
    let(:attributes) { { amount: "4000", date: "2026-11-20" } }

    subject(:call) { described_class.call(expense: expense, attributes: attributes) }

    context "when everything goes well" do
        it "creates the income pointing to the expense" do
            income = call
            expect(income).to be_an(Income).and be_persisted
            expect(income).to have_attributes(
                user: user, amount: 4000, date: Date.new(2026, 11, 20), description: "Reintegro: Cena", currency: "ARS"
            )
            expect(income.offset_data).to eq("target_type" => "movement", "target_id" => expense.id, "amount" => "4000.00")
        end

        it "updates the expense's reimbursed_amount in the same transaction" do
            call
            expect(expense.reload.reimbursed_amount).to eq 4000
        end

        context "with who reimburses and how" do
            let(:attributes) { { amount: "4000", beneficiary: "Juan", payment_method: "credit_card", credit_card: "visa" } }

            it "stores them on the income" do
                expect(call).to have_attributes(beneficiary: "Juan", payment_method: "credit_card", credit_card: "visa")
            end
        end

        it "always uses the expense currency, even if another one is sent" do
            usd_expense = create :expense, :without_category, user: user, amount: 20, currency: "USD"
            income = described_class.call(expense: usd_expense, attributes: { amount: "15", currency: "ARS" })
            expect(income.currency).to eq "USD"
        end

        it "leaves who and how empty when they aren't given" do
            expect(call).to have_attributes(beneficiary: nil, payment_method: nil, credit_card: nil)
        end

        it "allows reimbursing up to the full amount" do
            described_class.call(expense: expense, attributes: { amount: "6000" })
            expect { call }.to change(Income, :count).by(1)
            expect(expense.reload.reimbursed_amount).to eq 10_000
        end
    end

    context "when the second write fails" do
        before do
            allow_any_instance_of(Expense).to receive(:recalculate_reimbursed_amount!)
                .and_raise(ActiveRecord::RecordInvalid.new(expense))
        end

        it "rolls back the income that was already inserted" do
            expect { call }.to raise_error(ActiveRecord::RecordInvalid)
            expect(Income.count).to eq 0
            expect(expense.reload.reimbursed_amount).to eq 0
        end
    end

    context "when the income is invalid" do
        let(:attributes) { { amount: "4000", payment_method: "bitcoin" } }

        it "raises and persists nothing" do
            expect { call }.to raise_error(ActiveRecord::RecordInvalid, /Payment method/)
            expect(Income.count).to eq 0
            expect(expense.reload.reimbursed_amount).to eq 0
        end
    end

    context "when the payment method is invalid" do
        let(:attributes) { { amount: "4000", payment_method: "credit_card" } }

        it "raises because the card is missing and persists nothing" do
            expect { call }.to raise_error(ActiveRecord::RecordInvalid, /Credit card can't be blank/)
            expect(Income.count).to eq 0
        end
    end

    context "when it goes over what's left to reimburse" do
        before { described_class.call(expense: expense, attributes: { amount: "7000" }) }

        it "raises ReimbursementExceedsExpenseError and persists nothing" do
            expect { call }.to raise_error(ReimbursementExceedsExpenseError) { |error|
                expect(error.details).to eq(amount: "4000.00", available: "3000.00")
            }
            expect(Income.count).to eq 1
            expect(expense.reload.reimbursed_amount).to eq 7000
        end
    end

    context "when the amount isn't a number" do
        let(:attributes) { { amount: "mucho" } }

        it { expect { call }.to raise_error(InvalidParameterError) }
    end

    it "locks the expense row before reading the total" do
        expect(expense).to receive(:lock!).and_call_original
        call
    end
end
