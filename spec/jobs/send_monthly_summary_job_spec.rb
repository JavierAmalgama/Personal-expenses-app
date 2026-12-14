require "rails_helper"

RSpec.describe SendMonthlySummaryJob do
    let(:october) { Date.new(2026, 10, 1) }
    let(:setting) { create :user_setting, monthly_budget: 100_000, budget_currency: "ARS" }
    let(:user) { setting.user }
    let(:deliveries) { ActionMailer::Base.deliveries }

    before do
        ActionMailer::Base.deliveries.clear
        create :expense, user: user, date: Date.new(2026, 10, 3), amount: 80_000
        create :expense, user: user, date: Date.new(2026, 10, 9), amount: 50_000, currency: "USD"
    end

    def run_job
        described_class.perform_now(user.id, october)
    end

    it "mails what was spent in the budget's currency against the budget" do
        run_job

        expect(deliveries.size).to eq 1
        expect(deliveries.last.to).to eq [ user.email ]
        expect(deliveries.last.text_part.body.to_s).to include("ARS 80000.00", "ARS 100000.00", "sobraron ARS 20000.00")
        expect(user.monthly_summaries.sole).to have_attributes(month: october, spent_total: 80_000, budget: 100_000)
        expect(user.monthly_summaries.sole).to be_sent
    end

    it "sends a single mail when it runs twice" do
        run_job
        expect { run_job }.not_to change { deliveries.size }.from(1)
        expect(MonthlySummary.count).to eq 1
    end

    it "keeps the budget it had on the first run" do
        create :monthly_summary, user: user, month: october, budget: 70_000, spent_total: nil

        run_job

        expect(user.monthly_summaries.sole).to have_attributes(budget: 70_000, spent_total: 80_000)
        expect(deliveries.last.text_part.body.to_s).to include("pasaste por ARS 10000.00")
    end

    context "when the mail fails" do
        before do
            allow(MonthlySummaryMailer).to receive(:summary).and_raise(Net::ReadTimeout)
        end

        it "raises so Sidekiq retries, and leaves the summary unsent" do
            expect { run_job }.to raise_error(Net::ReadTimeout)
            expect(MonthlySummary.find_by(user: user, month: october)).not_to be_sent
        end

        it "sends it on the retry" do
            expect { run_job }.to raise_error(Net::ReadTimeout)
            allow(MonthlySummaryMailer).to receive(:summary).and_call_original

            run_job

            expect(deliveries.size).to eq 1
        end
    end

    it "does nothing when the user removed the budget before it ran" do
        setting.update!(monthly_budget: nil)

        expect { run_job }.not_to change(MonthlySummary, :count)
        expect(deliveries).to be_empty
    end

    it "is discarded when the user no longer exists" do
        expect { described_class.perform_now(invalid_id_for(User), october) }.not_to raise_error
    end
end
