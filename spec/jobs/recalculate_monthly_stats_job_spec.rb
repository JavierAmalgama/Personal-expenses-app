require "rails_helper"

RSpec.describe RecalculateMonthlyStatsJob do
    let(:user) { create :user }
    let(:october) { Date.new(2026, 10, 1) }

    describe "enqueueing from Movement" do
        it "enqueues the movement's month when it's created" do
            expect { create :expense, user: user, date: Date.new(2026, 10, 12) }
                .to have_enqueued_job(described_class).with(user.id, october).exactly(:once)
        end

        it "enqueues the movement's month when it's updated" do
            movement = create :expense, user: user, date: Date.new(2026, 10, 12)

            expect { movement.update!(amount: 10) }.to have_enqueued_job(described_class).with(user.id, october)
        end

        it "enqueues both months when the date moves to another month" do
            movement = create :expense, user: user, date: Date.new(2026, 10, 12)

            expect { movement.update!(date: Date.new(2026, 11, 2)) }
                .to have_enqueued_job(described_class).with(user.id, october)
                .and have_enqueued_job(described_class).with(user.id, Date.new(2026, 11, 1))
        end

        it "doesn't enqueue anything for an edit that can't change the totals" do
            movement = create :expense, user: user, date: Date.new(2026, 10, 12)

            expect { movement.update!(description: "otra cosa", notes: "nota") }.not_to have_enqueued_job(described_class)
        end

        it "enqueues the movement's month when it's destroyed" do
            movement = create :expense, user: user, date: Date.new(2026, 10, 12)

            expect { movement.destroy! }.to have_enqueued_job(described_class).with(user.id, october)
        end

        it "enqueues the months of the reimbursements an expense deletes along with it" do
            expense = create :expense, user: user, date: Date.new(2026, 10, 12)
            create :movement, :reimbursement, user: user, offset_target: expense, date: Date.new(2026, 12, 3), amount: 10

            expect { expense.destroy! }
                .to have_enqueued_job(described_class).with(user.id, october)
                .and have_enqueued_job(described_class).with(user.id, Date.new(2026, 12, 1))
        end

        it "still saves the movement when the queue is down" do
            allow(described_class).to receive(:perform_later).and_raise(RedisClient::CannotConnectError, "Connection refused")

            expect { create :expense, user: user, date: Date.new(2026, 10, 12) }.to change(Movement, :count).by(1)
        end

        it "enqueues once for a movement saved twice in the same transaction" do
            expect {
                Movement.transaction do
                    movement = create :expense, user: user, date: Date.new(2026, 10, 12)
                    movement.update!(description: "otra cosa")
                end
            }.to have_enqueued_job(described_class).with(user.id, october).exactly(:once)
        end

        it "doesn't enqueue anything when the save fails" do
            expect { Expense.create(user: user, date: Date.new(2026, 10, 12), amount: -1) }
                .not_to have_enqueued_job(described_class)
        end

        it "doesn't enqueue anything when the transaction rolls back" do
            expect {
                Movement.transaction do
                    create :expense, user: user, date: Date.new(2026, 10, 12)
                    raise ActiveRecord::Rollback
                end
            }.not_to have_enqueued_job(described_class)
        end
    end

    describe "#perform" do
        it "recalculates the month's stats once the job runs" do
            perform_enqueued_jobs do
                create :expense, user: user, date: Date.new(2026, 10, 12), amount: 300
            end

            expect(user.monthly_stats.find_by(month: october, currency: "ARS").expenses_total).to eq 300
        end

        it "is discarded when the user no longer exists" do
            expect { described_class.perform_now(invalid_id_for(User), october) }.not_to raise_error
        end
    end
end
