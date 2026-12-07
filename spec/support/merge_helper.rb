module MergeHelper
  def expect_topics_consistent
    headless = Topic.where.not(id: Story.joins(:topic).where("topics.headline_id = stories.id").select(:topic_id))

    expect(Story.where(topic_id: nil).pluck(:id)).to eq([])
    expect(headless.pluck(:id, :headline_id)).to eq([])
    Topic.includes(:stories).find_each { expect(it.stories_count).to eq(it.stories.size) }
  end
end

RSpec.configure do |config|
  config.include MergeHelper
end
