class StoriesRemoveDomainId < ActiveRecord::Migration[8.1]
  def up
    add_column :stories, :domain_name, :string, collation: "NOCASE"
    execute <<~SQL
      UPDATE stories
      SET domain_name = (SELECT lower(domains.domain_name) FROM domains WHERE domains.id = stories.domain_id)
    SQL
    Story.where.not(url: nil).pluck(:id, :url, :domain_name).each do |id, url, domain_name|
      current = Utils.domain_name_of(url)
      Story.where(id:).update_all(domain_name: current) if current != domain_name
    end
    add_index :stories, [:domain_name, :origin_id]

    remove_reference :stories, :domain, index: true, foreign_key: true
    remove_column :domains, :stories_count
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
