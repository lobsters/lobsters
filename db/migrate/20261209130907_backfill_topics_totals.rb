class BackfillTopicsTotals < ActiveRecord::Migration[8.1]
  def up
    Story.includes(:topic).find_each(&:update_cached_columns)
  end

  def down
  end
end
