class ReadRibbon < ApplicationRecord
  belongs_to :user
  belongs_to :story

  def is_unread? comment
    return false if !user || new_record?

    (comment.created_at > updated_at) && (comment.user_id != user.id)
  end

  # I mostly extracted this method so there's an easy seam for /s/fieikd
  # { story_id => count of unread comments }
  def unread_counts stories
    return Hash.new(0) if !user || new_record?

    Comment
      .where(story_id: stories.map(&:id))
      .where("comments.created_at > ?", updated_at)
      .where.not(user_id: user_id)
      .group(:story_id)
      .count
      .tap { it.default = 0 }
  end

  # don't add callbacks to this model; for performance the read tracking in
  # StoriesController uses .bump and RepliesController uses update_all, etc.

  def self.expire_old_ribbons!
    where("updated_at < ?", 1.year.ago).delete_all
  end

  # save without callbacks, validation, or transaction
  def bump
    if new_record?
      save!
    else
      update_column(:updated_at, Time.now.utc)
    end
  end
end
