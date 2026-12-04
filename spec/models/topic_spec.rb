require "rails_helper"

describe Topic do
  describe "of a new story" do
    it "has the story as its headline story" do
      story = create(:story)

      expect(story.reload.topic.headline).to eq(story)
      expect(story.topic.stories).to eq([story])
    end
  end

  describe "of a merged story" do
    it "is the topic of the story it is merged into" do
      headline = create(:story)
      story = create(:story)
      own_topic = story.topic

      story.merge_into(headline)
      story.save!

      expect(story.reload.topic).to eq(headline.topic)
      expect(Topic.where(id: own_topic.id)).to be_empty
    end
  end

  describe "of an unmerged story" do
    it "is a topic of its own again" do
      headline = create(:story)
      story = create(:story, :merged, merged_into: headline)

      story.unmerge
      story.save!

      expect(story.reload.topic.headline).to eq(story)
      expect(headline.reload.topic.stories).to eq([headline])
    end
  end
end
