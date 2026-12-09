class DropMergeStorageFromStories < ActiveRecord::Migration[8.1]
  def up
    remove_index :stories, name: "index_stories_on_merged_story_id_and_hotness"
    remove_index :stories, name: "hotness_idx"
    remove_index :stories, name: "index_stories_on_last_comment_at"
    remove_columns :stories, :merged_story_id, :hotness, :stories_count
    execute "ANALYZE stories"
  end

  def down
    add_column :stories, :hotness, :decimal, precision: 20, scale: 10, default: 0.0, null: false
    add_column :stories, :stories_count, :integer, default: 0, null: false
    add_reference :stories, :merged_story, foreign_key: {to_table: :stories, on_delete: :nullify}, index: false
    add_index :stories, [:merged_story_id, :hotness]
    add_index :stories, :hotness, name: "hotness_idx"
    add_index :stories, :last_comment_at
  end
end
