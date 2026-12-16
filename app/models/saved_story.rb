class SavedStory < ApplicationRecord
  belongs_to :user
  belongs_to :story

  validates :story_id, uniqueness: {scope: :user_id}

  scope :by, ->(user) { where(user: user) }

  include Token

  def self.save_story_for_user(story, user)
    SavedStory.where(story:, user:).first_or_initialize.save!
  end

  def self.unsave_story_for_user(story, user)
    story.topic.unsave_for(user)
  end
end
