# Kludge for AR deleting data, from https://github.com/rails/rails/pull/58709
module SqliteMigrationDisablesForeignKeys
  private

  def ddl_transaction(migration, &block)
    # disable FKs
    connection.disable_referential_integrity do
      super(migration) do
        block.call
        # check FKs after
        connection.check_all_foreign_keys_valid!
      end
    end
  end
end

ActiveRecord::Migrator.prepend(SqliteMigrationDisablesForeignKeys)
