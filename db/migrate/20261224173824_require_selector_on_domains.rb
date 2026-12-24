class RequireSelectorOnDomains < ActiveRecord::Migration[8.1]
  def up
    execute "DELETE FROM domains WHERE trim(coalesce(selector, '')) = '' OR trim(coalesce(replacement, '')) = ''"
    change_column_null :domains, :selector, false
    change_column_null :domains, :replacement, false
  end

  def down
    change_column_null :domains, :selector, true
    change_column_null :domains, :replacement, true
  end
end
