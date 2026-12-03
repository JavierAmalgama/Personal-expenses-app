class AddTypeToMovements < ActiveRecord::Migration[7.1]
  def up
    add_column :movements, :type, :string
    execute "UPDATE movements SET type = INITCAP(kind::text)"
    change_column_null :movements, :type, false
    add_index :movements, [ :user_id, :type ]
  end

  def down
    remove_index :movements, [ :user_id, :type ]
    remove_column :movements, :type
  end
end
