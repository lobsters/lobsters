class MoveDomainBansToOrigins < ActiveRecord::Migration[8.1]
  def up
    # find domains that have been moderated and don't have origins
    hosts = select_rows <<~SQL
      SELECT lower(domain), created_at FROM domains
      WHERE domain NOT IN (SELECT identifier FROM origins)
        AND id IN (SELECT domain_id FROM moderations)
    SQL
    # create matching origins for them
    hosts.each do |host, created_at|
      execute <<~SQL
        INSERT INTO origins (identifier, token, created_at, updated_at)
        VALUES (#{quote(host)}, #{quote(TypeID.new("origin").to_s)}, #{quote(created_at)}, CURRENT_TIMESTAMP)
      SQL
    end

    # copy domains bans to origins, unless the origin's already banned (only pissedconsumer[dot]com)
    execute <<~SQL
      UPDATE origins
      SET (banned_at, banned_by_user_id, banned_reason) =
        (SELECT banned_at, banned_by_user_id, banned_reason FROM domains WHERE domain = origins.identifier)
      WHERE banned_at IS NULL AND identifier IN (SELECT domain FROM domains WHERE banned_at IS NOT NULL)
    SQL

    # point each domain modlog entry at its origin
    execute <<~SQL
      UPDATE moderations
      SET origin_id = (
        SELECT origins.id FROM origins JOIN domains ON domains.domain = origins.identifier
        WHERE domains.id = moderations.domain_id)
      WHERE domain_id IS NOT NULL
    SQL

    # this kind of scary edit is why deploys with migrations take backups
    remove_columns :domains, :banned_at, :banned_by_user_id, :banned_reason
    remove_column :moderations, :domain_id
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
