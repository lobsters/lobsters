module MergeHelper
  def expect_topics_consistent
    headless = Topic.where.not(id: Story.joins(:topic).where("topics.headline_id = stories.id").select(:topic_id))

    expect(Story.where(topic_id: nil).pluck(:id)).to eq([])
    expect(headless.pluck(:id, :headline_id)).to eq([])
    Topic.includes(:stories).find_each do |topic|
      expect(topic).to have_attributes(
        stories_count: topic.stories.size,
        comments_count: Comment.active.where(story: topic.stories).count,
        last_comment_at: Comment.where(story: topic.stories).maximum(:created_at)
      )
    end
  end
end

RSpec.configure do |config|
  config.include MergeHelper
end
