require "rails_helper"

# How ActiveRecord transactions nest. Not app behavior: documents what the reimbursement relies on.
RSpec.describe "ActiveRecord transactions" do
    let(:user) { create :user }

    def create_expense(description)
        create :expense, :without_category, user: user, description: description
    end

    it "rolls back everything when an exception escapes the block" do
        expect {
            Movement.transaction do
                create_expense("first")
                raise ActiveRecord::RecordInvalid
            end
        }.to raise_error(ActiveRecord::RecordInvalid)

        expect(Movement.where(description: "first")).not_to exist
    end

    it "swallows ActiveRecord::Rollback and still rolls back" do
        Movement.transaction do
            create_expense("first")
            raise ActiveRecord::Rollback
        end

        expect(Movement.where(description: "first")).not_to exist
    end

    it "ignores ActiveRecord::Rollback in a nested transaction without requires_new" do
        Movement.transaction do
            create_expense("outer")
            Movement.transaction do
                create_expense("inner")
                raise ActiveRecord::Rollback
            end
        end

        # The inner block joined the outer transaction, so the Rollback didn't undo anything.
        expect(Movement.where(description: %w[outer inner]).count).to eq 2
    end

    it "rolls back only the inner part with requires_new (a savepoint)" do
        Movement.transaction do
            create_expense("outer")
            Movement.transaction(requires_new: true) do
                create_expense("inner")
                raise ActiveRecord::Rollback
            end
        end

        expect(Movement.where(description: "outer")).to exist
        expect(Movement.where(description: "inner")).not_to exist
    end
end
