class CreateTopics < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    create_table :topics do |t|
      t.bigint :headline_id, null: false, index: {unique: true}
      t.integer :score, default: 1, null: false
      t.decimal :hotness, precision: 20, scale: 10, default: 0.0, null: false, index: true
      t.integer :comments_count, default: 0, null: false
      t.integer :stories_count, default: 1, null: false
      t.datetime :last_comment_at, index: true
      t.timestamps
      t.foreign_key :stories, column: :headline_id
    end

    add_reference :stories, :topic, foreign_key: true
    execute "ANALYZE stories"

    create_topics
  end

  def down
    remove_reference :stories, :topic, foreign_key: true
    drop_table :topics
  end

  def create_topics
    Story.in_batches(of: 500) do |stories|
      headlines = Story.where(id: stories.select("coalesce(merged_story_id, id)")).pluck(:id, :created_at, :updated_at)
      Topic.upsert_all(
        headlines.map { |id, created_at, updated_at| {headline_id: id, created_at: created_at || updated_at, updated_at: created_at || updated_at} },
        unique_by: :headline_id
      )
      stories.update_all("topic_id = (select id from topics where topics.headline_id = coalesce(stories.merged_story_id, stories.id))")
    end
  end
end
