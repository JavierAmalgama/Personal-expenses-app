# Denormalized total of the reimbursements of an expense, kept in sync inside the reimbursement transaction.
class AddReimbursedAmountToMovements < ActiveRecord::Migration[7.1]
  def up
    add_column :movements, :reimbursed_amount, :decimal, precision: 12, scale: 2, default: 0, null: false
    execute <<~SQL
      UPDATE movements AS expenses
      SET reimbursed_amount = totals.amount
      FROM (
        SELECT (offset_data->>'target_id')::bigint AS expense_id, SUM((offset_data->>'amount')::numeric) AS amount
        FROM movements
        WHERE type = 'Income' AND offset_data->>'target_type' = 'movement'
        GROUP BY 1
      ) AS totals
      WHERE expenses.id = totals.expense_id AND expenses.type = 'Expense'
    SQL
  end

  def down
    remove_column :movements, :reimbursed_amount
  end
end
