class BackfillTopicsStoriesCount < ActiveRecord::Migration[8.1]
  def up
    Topic.find_each(&:update_cached_columns)
  end

  def down
  end
end
