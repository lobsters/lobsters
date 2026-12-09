require "rails_helper"

describe Topic do
  describe "of a new story" do
    it "has the story as its headline story" do
      story = create(:story)

      expect(story.reload.topic.headline).to eq(story)
      expect(story.topic.stories).to eq([story])
      expect_topics_consistent
    end
  end

  describe "#multi?" do
    it "is true of a topic with several stories, and single? of a topic with one" do
      headline = create(:story)
      alone = create(:story)

      create(:story, :merged, merged_into: headline)

      expect(headline.reload.topic).to be_multi
      expect(headline.topic).not_to be_single
      expect(alone.reload.topic).to be_single
      expect(alone.topic).not_to be_multi
    end
  end

  describe "#update_cached_columns" do
    let(:user) { create(:user) }
    let(:headline) { create(:story) }
    let(:story) { create(:story) }

    it "counts the stories and the active comments of the topic" do
      merged = create(:story, :merged, merged_into: headline)
      create(:comment, story: headline)
      create(:comment, story: merged)
      deleted = create(:comment, story: merged)
      deleted.delete_for_user(deleted.user)

      expect(headline.topic.reload).to have_attributes(stories_count: 2, comments_count: 2)
      expect(story.topic.reload).to have_attributes(stories_count: 1, comments_count: 0)
    end

    it "takes last_comment_at from the newest comment on any story of the topic" do
      merged = create(:story, :merged, merged_into: headline)
      earlier = Time.zone.local(2026, 1, 2, 3, 4, 5)
      later = earlier + 1.day
      create(:comment, story: headline, created_at: earlier)
      create(:comment, story: merged, created_at: later)

      expect(headline.topic.reload.last_comment_at).to eq(later)

      merged.topic.unmerge!(merged)

      expect(headline.topic.reload.last_comment_at).to eq(earlier)
      expect(merged.reload.topic.last_comment_at).to eq(later)
    end

    it "recalculates the hotness when a merged story gets a vote" do
      popular = create(:story, score: 5)
      merged = create(:story, :merged, merged_into: popular)
      before = popular.topic.reload.hotness

      Vote.on(story: merged, vote: 1, user: user)

      expect(popular.topic.reload.hotness).to be < before
    end

    it "does nothing for a topic that a merge deleted" do
      stale = Story.find(story.id)
      stale_with_topic = Story.find(story.id).tap(&:topic)
      headline.topic.merge!(story)

      expect { stale.update!(title: "A stale story object") }.not_to raise_error
      expect { stale_with_topic.update!(title: "Another stale story object") }.not_to raise_error
      expect_topics_consistent
    end
  end

  describe ".hotness_for" do
    it "ranks higher scores hotter, which is lower" do
      created_at = 1.day.ago
      low = create(:topic, story_attributes: {created_at:})
      high = create(:topic, story_attributes: {create_votes: 5, created_at:})

      expect(high.reload.hotness).to be < low.reload.hotness
    end

    it "ranks newer stories hotter" do
      old = create(:topic, story_attributes: {created_at: 2.days.ago})
      new = create(:topic)

      expect(new.reload.hotness).to be < old.reload.hotness
    end

    it "counts the scores of merged stories" do
      created_at = 1.day.ago
      alone = create(:topic, story_attributes: {created_at:})
      merged = create(:topic, stories_count: 2, story_attributes: {created_at:})

      expect(merged.reload.hotness).to be < alone.reload.hotness
    end
  end

  describe "#hotness" do
    let(:story) do
      create(:story, url: "https://example.com", user_is_author: true)
    end

    before do
      create(:comment, story: story, score: 1, flags: 5)
      create(:comment, story: story, score: -9, flags: 10)
      # stories stop accepting comments after a while, but this calculation is
      # based on created_at, so set that to a known value after posting comments
      story.update!(created_at: Time.zone.at(0))
    end

    context "with positive base" do
      it "return correct score" do
        expect(story.reload.topic.hotness.to_f).to eq(-0.7271213)
      end
    end

    context "with negative base" do
      before do
        tag = create(:tag, hotness_mod: -10)
        story.update!(tags: [tag])
      end

      it "return correct score" do
        expect(story.reload.topic.hotness.to_f).to eq 9.44897
      end
    end
  end

  describe "#merge!" do
    it "merges the story into the topic" do
      headline = create(:story)
      story = create(:story)
      left = story.topic

      headline.topic.merge!(story)

      expect(story.reload).to be_subhead
      expect(story.headline).to eq(headline)
      expect(headline.reload.topic.stories_headline_first.to_a).to eq([headline, story])
      expect(headline.topic.stories_count).to eq(2)
      expect(Topic.where(id: left.id)).to be_empty
      expect_topics_consistent
    end

    it "moves a merged story between topics" do
      old_headline = create(:story)
      new_headline = create(:story)
      story = create(:story, :merged, merged_into: old_headline)

      new_headline.topic.merge!(story)

      expect(story.reload.headline).to eq(new_headline)
      expect(old_headline.reload.topic.stories_count).to eq(1)
      expect(new_headline.reload.topic.stories_count).to eq(2)
    end

    it "refuses to merge a story into itself" do
      story = create(:story)

      expect { story.topic.merge!(story) }.to raise_error(ActiveRecord::RecordInvalid, /cannot be itself/)
      expect(story.reload).not_to be_subhead
    end

    it "merges into the headline story when the target is a merged story" do
      headline = create(:story)
      merged = create(:story, :merged, merged_into: headline)
      story = create(:story)

      merged.topic.merge!(story)

      expect(story.reload.headline).to eq(headline)
      expect(headline.reload.topic.stories_headline_first.to_a).to eq([headline, merged, story])
      expect(headline.topic.stories_count).to eq(3)
      expect_topics_consistent
    end

    it "moves the story's merged stories to the new headline story" do
      headline = create(:story)
      story = create(:story)
      merged = create(:story, :merged, merged_into: story)
      create(:comment, story: story)
      create(:comment, story: merged)

      headline.topic.merge!(story)

      expect(merged.reload.headline).to eq(headline)
      expect(headline.reload.topic.stories_headline_first.to_a).to eq([headline, story, merged])
      expect(headline.topic.stories_count).to eq(3)
      expect(Topic.count).to eq(1)
      expect_topics_consistent
    end

    it "refuses the merge when a story that would move along is invalid" do
      headline = create(:story)
      story = create(:story)
      merged = create(:story, :merged, merged_into: story)
      merged.update_column(:title, "SCREAMING TITLE FROM BEFORE THE RULE")

      expect { headline.topic.merge!(story.reload) }.to raise_error(ActiveRecord::RecordInvalid, /#{merged.short_id}/)

      expect(merged.reload.headline).to eq(story)
      expect(story.reload.headline).to eq(story)
      expect_topics_consistent
    end

    it "refuses to merge a headline story into one of its merged stories" do
      headline = create(:story)
      merged = create(:story, :merged, merged_into: headline)

      expect { merged.topic.merge!(headline) }.to raise_error(ActiveRecord::RecordInvalid, /cannot be itself/)
      expect(headline.reload).not_to be_subhead
      expect(merged.reload.headline).to eq(headline)
    end

    it "only saves a story that is already merged into the target" do
      mod = create(:user, :moderator)
      headline = create(:story)
      story = create(:story, :merged, merged_into: headline)
      story.assign_attributes(title: "A new title", editor: mod, moderation_reason: "typo", tags_was: story.tags.to_a)

      headline.topic.merge!(story)

      expect(story.reload.title).to eq("A new title")
      expect(story.headline).to eq(headline)
      expect(Moderation.where(story:).map(&:action)).to all(start_with("changed title"))
      expect_topics_consistent
    end

    it "writes a modlog entry for the story and for each story that moves along, when a moderator merges" do
      mod = create(:user, :moderator)
      headline = create(:story, title: "A comonad is like tapas")
      story = create(:story)
      moved_along = create(:story, :merged, merged_into: story)
      story.reload
      story.assign_attributes(editor: mod, moderation_reason: "dupe", tags_was: story.tags.to_a)

      headline.topic.merge!(story)

      expect(Moderation.where(story: [story, moved_along])).to contain_exactly(
        have_attributes(story: story, moderator: mod, reason: "dupe", action: "merged into #{headline.short_id} (A comonad is like tapas)"),
        have_attributes(story: moved_along, moderator: mod, reason: "dupe", action: "merged into #{headline.short_id} (A comonad is like tapas)")
      )
    end
  end

  describe "#unmerge!" do
    it "gives the story its own topic again" do
      headline = create(:story)
      story = create(:story, :merged, merged_into: headline)

      story.topic.unmerge!(story)

      expect(story.reload).not_to be_subhead
      expect(story.headline).to eq(story)
      expect(story.topic.stories_headline_first.to_a).to eq([story])
      expect(headline.reload.topic.stories_headline_first.to_a).to eq([headline])
      expect(headline.topic.stories_count).to eq(1)
      expect_topics_consistent
    end

    it "changes nothing for a story that is alone in its topic" do
      story = create(:story)

      expect { story.topic.unmerge!(story) }.not_to change { story.reload.topic_id }
    end
  end
end
