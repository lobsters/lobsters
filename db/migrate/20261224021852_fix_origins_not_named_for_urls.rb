class FixOriginsNotNamedForUrls < ActiveRecord::Migration[8.1]
  def up
    Origin.find_each do |origin|
      next if Origin.valid_identifier?(origin.identifier)

      origin.stories.find_each do |story|
        current = Origin.for(story.url) or next
        current.update!(created_at: story.created_at) if current.new_record?
        story.update_column(:origin_id, current.id)
        Origin.reset_counters(current.id, :stories)
      end
      Origin.reset_counters(origin.id, :stories)

      origin.destroy! if !origin.banned? && origin.moderations.none? && !Story.exists?(origin_id: origin.id)
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
