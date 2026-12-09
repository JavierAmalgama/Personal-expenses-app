class CreateIdentities < ActiveRecord::Migration[7.1]
  def change
    create_table :identities do |t|
      t.references :user, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :provider, null: false
      t.string :uid, null: false
      t.string :email

      t.timestamps
    end
    add_index :identities, %i[provider uid], unique: true
    add_index :identities, %i[user_id provider], unique: true
  end
end
