class RemoveIsFollowingFromReadRibbons < ActiveRecord::Migration[8.1]
  def change
    remove_column :read_ribbons, :is_following, :boolean, default: true, null: false
  end
end
