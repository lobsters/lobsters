class NullStoryUrlWhenAbsent < ActiveRecord::Migration[8.1]
  def up
    change_column_default :stories, :url, from: "", to: nil
    execute "UPDATE stories SET url = NULL WHERE url = ''"
    Story.refresh_normalized_urls!
  end

  def down
    change_column_default :stories, :url, from: nil, to: ""
    execute "UPDATE stories SET url = '' WHERE url IS NULL"
    Story.refresh_normalized_urls!
  end
end
