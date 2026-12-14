require "rails_helper"

RSpec.describe ScheduleMonthlySummariesJob do
    let!(:with_budget) { create(:user_setting, monthly_budget: 100_000).user }
    let!(:without_budget) { create(:user_setting, monthly_budget: nil).user }
    let!(:without_settings) { create :user }

    it "enqueues one summary of the previous month per user with a budget" do
        travel_to Time.zone.local(2026, 11, 1, 11, 0) do
            expect { described_class.perform_now }
                .to have_enqueued_job(SendMonthlySummaryJob).with(with_budget.id, Date.new(2026, 10, 1)).exactly(:once)
        end
        expect(SendMonthlySummaryJob).not_to have_been_enqueued.with(without_budget.id, anything)
        expect(SendMonthlySummaryJob).not_to have_been_enqueued.with(without_settings.id, anything)
    end

    it "asks for December's summary on January 1st" do
        travel_to Time.zone.local(2027, 1, 1, 11, 0) do
            expect { described_class.perform_now }
                .to have_enqueued_job(SendMonthlySummaryJob).with(with_budget.id, Date.new(2026, 12, 1))
        end
    end

    describe "config/schedule.yml" do
        let(:schedule) { YAML.load_file(Rails.root.join("config/schedule.yml")) }

        it "runs this job at 8 AM Buenos Aires time on the 1st of every month" do
            entry = schedule.fetch("monthly_summary")
            cron = Fugit.parse_cron(entry.fetch("cron"))

            expect(entry.fetch("class").constantize).to eq described_class
            expect(cron.next_time(Time.utc(2026, 10, 15)).to_t.utc).to eq Time.utc(2026, 11, 1, 11, 0)
        end
    end
end
