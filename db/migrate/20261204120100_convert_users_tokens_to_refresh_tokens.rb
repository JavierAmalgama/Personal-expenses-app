# The old rows are long-lived opaque access tokens: none of them is a refresh token, so they are dropped.
class ConvertUsersTokensToRefreshTokens < ActiveRecord::Migration[7.1]
  def up
    execute "DELETE FROM users_tokens"

    rename_table :users_tokens, :refresh_tokens
    rename_column :refresh_tokens, :token, :token_digest
    rename_column :refresh_tokens, :valid_until, :expires_at
    change_column_null :refresh_tokens, :expires_at, false
    add_column :refresh_tokens, :revoked_at, :datetime
  end

  def down
    execute "DELETE FROM refresh_tokens"

    remove_column :refresh_tokens, :revoked_at
    change_column_null :refresh_tokens, :expires_at, true
    rename_column :refresh_tokens, :expires_at, :valid_until
    rename_column :refresh_tokens, :token_digest, :token
    rename_table :refresh_tokens, :users_tokens
  end
end
