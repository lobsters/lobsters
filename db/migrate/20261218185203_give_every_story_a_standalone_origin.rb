class GiveEveryStoryAStandaloneOrigin < ActiveRecord::Migration[8.1]
  def up
    remove_column :origins, :domain_id

    hosts = select_rows <<~SQL
      SELECT lower(domain), created_at FROM domains
      WHERE domain NOT IN (SELECT identifier FROM origins)
        AND id IN (SELECT domain_id FROM stories WHERE origin_id IS NULL)
    SQL
    hosts.each do |host, created_at|
      execute <<~SQL
        INSERT INTO origins (identifier, token, created_at, updated_at)
        VALUES (#{quote(host)}, #{quote(TypeID.new("origin").to_s)}, #{quote(created_at)}, CURRENT_TIMESTAMP)
      SQL
    end

    execute <<~SQL
      UPDATE stories
      SET origin_id = (
        SELECT origins.id FROM origins JOIN domains ON domains.domain = origins.identifier
        WHERE domains.id = stories.domain_id)
      WHERE origin_id IS NULL AND domain_id IS NOT NULL
    SQL
    execute "UPDATE origins SET stories_count = (SELECT count(*) FROM stories WHERE origin_id = origins.id)"
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
