class CreateMonthlySummaries < ActiveRecord::Migration[7.1]
  def change
    create_table :monthly_summaries do |t|
      t.references :user, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.date :month, null: false
      t.enum :currency, enum_type: "currency", null: false
      t.decimal :budget, precision: 12, scale: 2, null: false
      t.decimal :spent_total, precision: 12, scale: 2
      t.datetime :sent_at

      t.timestamps
    end
    add_index :monthly_summaries, %i[user_id month], unique: true
  end
end
