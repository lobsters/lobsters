class HiddenStory < ApplicationRecord
  belongs_to :user
  belongs_to :story

  validates :story_id, uniqueness: {scope: :user_id}

  scope :by, ->(user) { where(user: user) }

  include Token

  def self.hide_story_for_user(story, user)
    HiddenStory.where(story: story, user: user).first_or_initialize.save!
    story.update_score_and_recalculate!
  end

  def self.unhide_story_for_user(story, user)
    Vote.where(story: story, user: user, comment: nil, vote: -1).delete_all
    HiddenStory.where(story: story, user: user).delete_all
    story.update_score_and_recalculate!
  end
end
