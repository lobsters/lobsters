class RenameUserDeletionToDeactivation < ActiveRecord::Migration[8.1]
  def up
    rename_column :users, :deleted_at, :deactivated_at

    execute <<~SQL
      UPDATE mod_notes
      SET note = 'Attempted to log in after deactivating their account.',
        markeddown_note = '<p>Attempted to log in after deactivating their account.</p>' || char(10)
      WHERE note = 'Attempted to log in after deleting their account.'
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
