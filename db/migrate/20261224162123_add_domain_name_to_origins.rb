class AddDomainNameToOrigins < ActiveRecord::Migration[8.1]
  def up
    add_column :origins, :domain_name, :string, collation: "NOCASE"
    Origin.reset_column_information
    Origin.pluck(:id, :identifier).each do |id, identifier|
      Origin.where(id:).update_all(domain_name: Utils.domain_name_of("https://#{identifier}"))
    end
    add_index :origins, :domain_name
  end

  def down
    remove_index :origins, :domain_name
    remove_column :origins, :domain_name
  end
end
