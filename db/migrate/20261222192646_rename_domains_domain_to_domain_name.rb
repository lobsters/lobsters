class RenameDomainsDomainToDomainName < ActiveRecord::Migration[8.1]
  def change
    rename_column :domains, :domain, :domain_name
  end
end
