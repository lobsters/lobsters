class HiddenStory < ApplicationRecord
  belongs_to :user
  belongs_to :story

  validates :story_id, uniqueness: {scope: :user_id}

  scope :by, ->(user) { where(user: user) }

  include Token

  def self.hide_story_for_user(story, user)
    HiddenStory.where(story:, user:).first_or_initialize.save!
    story.update_score_and_recalculate!
  end

  def self.unhide_story_for_user(story, user)
    story.topic.unhide_for(user)
    story.update_score_and_recalculate!
  end
end
