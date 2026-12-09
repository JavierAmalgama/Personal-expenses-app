class CreateOauthHandoffCodes < ActiveRecord::Migration[7.1]
  def change
    create_table :oauth_handoff_codes do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string :token_digest, null: false, index: { unique: true }
      t.string :challenge, null: false
      t.datetime :expires_at, null: false
      t.datetime :used_at

      t.timestamps
    end
  end
end
