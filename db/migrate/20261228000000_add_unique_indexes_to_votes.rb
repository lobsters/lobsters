class AddUniqueIndexesToVotes < ActiveRecord::Migration[8.1]
  def up
    # keep the most recent of any duplicates; cached scores correct themselves on the next vote
    execute <<~SQL
      DELETE FROM votes WHERE id NOT IN (SELECT max(id) FROM votes GROUP BY user_id, story_id, comment_id)
    SQL

    # two partial indexes because NULLs are distinct in a unique index, and story votes have a null comment_id
    add_index :votes, [:user_id, :story_id], unique: true, where: "comment_id IS NULL",
      name: "index_votes_on_user_id_and_story_id_unique"
    add_index :votes, [:user_id, :comment_id], unique: true, where: "comment_id IS NOT NULL",
      name: "index_votes_on_user_id_and_comment_id_unique"
  end

  def down
    remove_index :votes, name: "index_votes_on_user_id_and_story_id_unique"
    remove_index :votes, name: "index_votes_on_user_id_and_comment_id_unique"
  end
end
