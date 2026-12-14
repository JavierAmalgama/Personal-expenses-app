class CreateMonthlyStats < ActiveRecord::Migration[7.1]
  def change
    create_table :monthly_stats do |t|
      t.references :user, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.date :month, null: false
      t.enum :currency, enum_type: "currency", null: false
      t.decimal :expenses_total, precision: 12, scale: 2, null: false, default: 0
      t.decimal :reimbursed_total, precision: 12, scale: 2, null: false, default: 0
      t.decimal :income_total, precision: 12, scale: 2, null: false, default: 0
      t.integer :movements_count, null: false, default: 0

      t.timestamps
    end
    add_index :monthly_stats, %i[user_id month currency], unique: true
  end
end
