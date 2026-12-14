require "rails_helper"

RSpec.describe CalculateMonthlyStats do
    subject(:calculate) { described_class.call(user: user, month: Date.new(2026, 10, 15)) }

    let(:user) { create :user }
    let(:october) { Date.new(2026, 10, 1) }

    def stat(currency)
        user.monthly_stats.find_by(month: october, currency: currency)
    end

    context "with movements in both currencies" do
        let!(:dinner) { create :expense, user: user, date: Date.new(2026, 10, 3), amount: 1000 }
        let!(:supermarket) { create :expense, user: user, date: Date.new(2026, 10, 20), amount: 500 }
        let!(:hotel) { create :expense, user: user, date: Date.new(2026, 10, 5), amount: 200, currency: "USD" }
        let!(:salary) { create :income, user: user, date: Date.new(2026, 10, 1), amount: 9000 }
        let!(:reimbursement) {
            create :movement, :reimbursement, user: user, offset_target: dinner,
                date: Date.new(2026, 10, 10), amount: 400
        }
        let!(:november_expense) { create :expense, user: user, date: Date.new(2026, 11, 1), amount: 999 }
        let!(:other_users_expense) { create :expense, date: Date.new(2026, 10, 3), amount: 777 }

        it "writes one row per currency, never mixing them" do
            calculate

            expect(stat("ARS")).to have_attributes(
                expenses_total: 1500, reimbursed_total: 400, income_total: 9000, movements_count: 4, net_spent: 1100
            )
            expect(stat("USD")).to have_attributes(expenses_total: 200, reimbursed_total: 0, movements_count: 1)
        end

        it "leaves the same rows when it runs twice" do
            calculate
            expect { described_class.call(user: user, month: october) }.not_to change {
                user.monthly_stats.order(:currency).map { |row| row.attributes.except("updated_at") }
            }
        end
    end

    it "removes the row of a currency that has no movements left" do
        hotel = create :expense, user: user, date: Date.new(2026, 10, 5), amount: 200, currency: "USD"
        calculate
        hotel.delete

        expect { described_class.call(user: user, month: october) }.to change { stat("USD") }.to(nil)
    end

    it "writes nothing for a month without movements" do
        expect(calculate).to be_empty
    end

    # Needs real commits so another connection can see them, hence no transactional fixture.
    describe "two recalculations of the same month at once" do
        self.use_transactional_tests = false

        after { user.destroy! }

        def hold_month_lock(month)
            locked = Queue.new
            released = Queue.new
            holder = Thread.new do
                ActiveRecord::Base.connection_pool.with_connection do
                    MonthlyStat.transaction do
                        described_class.lock_month!(user.id, month)
                        locked << true
                        released.pop
                    end
                end
            end
            locked.pop
            -> { released << true; holder.join }
        end

        def wait_for_blocked_advisory_lock
            Timeout.timeout(2) do
                sleep 0.01 until MonthlyStat.connection.select_value(
                    "SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND NOT granted"
                ).positive?
            end
        end

        def recalculate_in_thread(month)
            Thread.new { ActiveRecord::Base.connection_pool.with_connection { described_class.call(user: user, month: month) } }
        end

        it "waits for the one already running and then reads what was committed meanwhile" do
            create :expense, user: user, date: Date.new(2026, 10, 3), amount: 100
            release = hold_month_lock(october)

            waiting = recalculate_in_thread(october)
            wait_for_blocked_advisory_lock

            create :expense, user: user, date: Date.new(2026, 10, 20), amount: 50
            release.call
            waiting.join

            expect(stat("ARS").expenses_total).to eq 150
        end

        it "doesn't make another month wait" do
            release = hold_month_lock(Date.new(2026, 11, 1))

            expect(recalculate_in_thread(october).join(2)).to be_truthy
        ensure
            release&.call
        end
    end
end
