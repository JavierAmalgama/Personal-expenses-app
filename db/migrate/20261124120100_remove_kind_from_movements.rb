class RemoveKindFromMovements < ActiveRecord::Migration[7.1]
  def up
    remove_column :movements, :kind
  end

  def down
    add_column :movements, :kind, :enum, enum_type: :movement_kind
    execute "UPDATE movements SET kind = LOWER(type)::movement_kind"
    change_column_null :movements, :kind, false
  end
end
