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

  describe "of an unmerged story" do
    let(:headline) { create(:story) }

    it "gives the story the hides and saves of the topic it leaves" do
      hider, saver = create_list(:user, 2)
      late = create(:story, :merged, merged_into: headline)
      HiddenStory.create!(user: hider, story: headline)
      SavedStory.create!(user: saver, story: headline)

      late.topic.unmerge!(late)

      expect(Topic.not_hidden_by(hider)).not_to include(late.reload.topic)
      expect(Topic.saved_by(saver)).to include(late.topic)
    end

    it "gives the story the user's newest read ribbon of the topic it leaves" do
      reader, rereader = create_list(:user, 2)
      late = create(:story, :merged, merged_into: headline)
      ReadRibbon.create!(user: reader, story: headline, updated_at: 1.hour.ago)
      ReadRibbon.create!(user: rereader, story: headline, updated_at: 1.hour.ago)
      own = ReadRibbon.create!(user: rereader, story: late, updated_at: 2.days.ago)

      late.topic.unmerge!(late)

      expect(ReadRibbon.where(user: reader, story: late).sole.updated_at).to be_within(1.second).of(1.hour.ago)
      expect(ReadRibbon.where(user: rereader, story: late).sole).to have_attributes(id: own.id, updated_at: be_within(1.second).of(1.hour.ago))
    end

    it "leaves the topic unhidden when the user hid only the story" do
      hider = create(:user)
      late = create(:story, :merged, merged_into: headline)
      HiddenStory.hide_story_for_user(late, hider)

      late.topic.unmerge!(late)

      expect(Topic.hidden_by(hider)).to eq([late.reload.topic])
    end
  end

  describe "#update_cached_columns" do
    let(:user) { create(:user) }
    let(:headline) { create(:story) }
    let(:story) { create(:story) }

    it "counts voters once per topic" do
      merged = create(:story, :merged, merged_into: headline)
      Vote.on(story: headline, vote: 1, user:)
      Vote.on(story: merged, vote: 1, user:)

      expect(headline.reload.topic.score).to eq(3)
      expect([headline.score, merged.reload.score]).to eq([2, 2])
    end

    it "counts an upvote and not the flag of a voter who did both" do
      merged = create(:story, :merged, merged_into: headline)
      Vote.on(story: headline, vote: 1, user:)
      Vote.on(story: merged, vote: -1, user:, reason: "O")

      expect(headline.reload.topic.score).to eq(3)
    end

    it "also ignores flags from commenters" do
      merged = create(:story, :merged, merged_into: headline)
      commenter = create(:user)
      create(:comment, story: merged, user: commenter)
      Vote.on(story: merged, vote: -1, user:, reason: "O")
      Vote.on(story: merged, vote: -1, user: commenter, reason: "O")

      expect(merged.reload.score).to eq(0)
      expect(headline.reload.topic.score).to eq(1)
    end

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

  describe ".base" do
    let(:user) { create(:user) }
    let(:mod) { create(:user, :moderator) }
    let!(:stories) {
      [
        create(:story),
        create(:story, :deleted),
        create(:story, :deleted, user: user),
        create(:story, score: -1, user: create(:user, :banned)),
        create(:story, :merged)
      ]
    }

    it "lists the topics whose headline story the user can see" do
      [nil, user, mod].each do |viewer|
        visible = Topic.includes(:headline).select { it.headline.can_be_seen_by_user?(viewer) }

        expect(Topic.base(viewer)).to match_array(visible)
      end
    end
  end

  describe ".hottest" do
    let(:user) { create(:user) }
    let(:cold) { create(:story, created_at: 3.days.ago) }
    let(:hot) { create(:story) }

    it "orders topics by hotness" do
      expect(Topic.hottest).to eq([hot.topic, cold.topic])
    end

    it "leaves out a topic whose headline story is negative, hidden by the user or has an excluded tag" do
      tag = create(:tag)
      create(:story, score: -1)
      create(:story, tags: [tag])
      HiddenStory.hide_story_for_user(cold, user)

      expect(Topic.hottest(user, [tag.id])).to eq([hot.topic])
    end

    it "leaves out a topic when the user hid any of its stories" do
      story = create(:story)
      HiddenStory.hide_story_for_user(story, user)
      hot.topic.merge!(story)

      expect(Topic.hottest(user)).to eq([cold.topic])
      expect(Topic.hottest(create(:user))).to eq([hot.topic, cold.topic])
    end
  end

  describe ".active" do
    let(:user) { create(:user) }
    let(:quiet) { create(:story) }
    let(:busy) { create(:story) }

    before do
      create(:comment, story: quiet, created_at: 1.hour.ago)
      create(:comment, story: busy)
    end

    it "orders topics by the newest comment on any of their stories" do
      expect(Topic.active(nil)).to eq([busy.topic, quiet.topic])

      merged = create(:story, :merged, merged_into: quiet)
      create(:comment, story: merged, created_at: 1.minute.from_now)

      expect(Topic.active(nil)).to eq([quiet.topic, busy.topic])
    end

    it "leaves out a topic whose headline story is hidden by the user or has an excluded tag" do
      tag = create(:tag)
      create(:story, tags: [tag])
      HiddenStory.hide_story_for_user(busy, user)

      expect(Topic.active(user, [tag.id])).to eq([quiet.topic])
    end
  end

  describe ".tagged" do
    it "lists the topics whose headline story has one of the tags, newest first" do
      tags = create_list(:tag, 2)
      older = create(:story, tags: tags, created_at: 1.day.ago)
      newer = create(:story, tags: [tags.first])
      create(:story)
      create(:story, tags: tags, score: -1)
      create(:story, :merged, tags: tags)

      expect(Topic.tagged(nil, tags)).to eq([newer.topic, older.topic])
    end
  end

  describe ".categories" do
    it "lists the topics whose headline story has a tag of one of the categories" do
      tags = create_list(:tag, 2)
      category = create(:category, tags: tags)
      story = create(:story, tags: tags)
      create(:story)

      expect(Topic.categories(nil, [category])).to eq([story.topic])
    end
  end

  describe ".top" do
    it "orders the topics of the interval by their score, then newest" do
      create(:story, created_at: 3.months.ago).topic.update_columns(score: 9)
      low = create(:story, created_at: 2.days.ago, score: 7)
      tied = create(:story, created_at: 4.days.ago)
      high = create(:story, created_at: 3.days.ago)
      low.topic.update_columns(score: 2)
      [tied, high].each { it.topic.update_columns(score: 5) }

      expect(Topic.top(nil, {dur: 7, intv: "day"})).to eq([high.topic, tied.topic, low.topic])
    end

    it "raises on an interval that is not known" do
      expect { Topic.top(nil, {dur: 7, intv: "wrong"}) }.to raise_error(ArgumentError)
    end
  end

  describe ".hidden and .saved" do
    let(:user) { create(:user) }
    let(:cold) { create(:story, created_at: 3.days.ago) }
    let(:hot) { create(:story) }
    let(:merged) { create(:story, :merged, merged_into: hot) }

    it "lists the topics with a story the user hid, by hotness" do
      create(:story)
      [cold, merged].each { HiddenStory.hide_story_for_user(it, user) }

      expect(Topic.hidden(user)).to eq([hot.topic, cold.topic])
      expect(Topic.hidden(nil)).to be_empty
    end

    it "lists the topics with a story the user saved, by hotness" do
      create(:story)
      [cold, merged].each { SavedStory.save_story_for_user(it, user) }

      expect(Topic.saved(user)).to eq([hot.topic, cold.topic])
      expect(Topic.saved(nil)).to be_empty
    end

    it "leaves out a topic whose headline story has an excluded tag" do
      tag = create(:tag)
      tagged = create(:story, tags: [tag])
      [hot, tagged].each do
        HiddenStory.hide_story_for_user(it, user)
        SavedStory.save_story_for_user(it, user)
      end

      expect(Topic.hidden(user, [tag.id])).to eq([hot.topic])
      expect(Topic.saved(user, [tag.id])).to eq([hot.topic])
    end
  end

  describe ".to_mastodon" do
    it "lists the hottest new topics whose headline story has 2 points and is not posted" do
      story = create(:story, score: 2)
      create(:story, score: 1)
      create(:story, score: 2, mastodon_id: "1")
      create(:story, score: 2, created_at: 3.days.ago)
      create(:story, score: 2, tags: [create(:tag, tag: "meta")])
      create(:story, :merged, score: 2)

      expect(Topic.to_mastodon).to eq([story.topic])
    end
  end

  describe ".hydrate" do
    it "selects the user's vote, hide and save of each topic's headline story" do
      user = create(:user)
      voted, hidden, saved = create_list(:story, 3)
      Vote.on(vote: 1, user:, story: voted)
      HiddenStory.hide_story_for_user(hidden, user)
      SavedStory.save_story_for_user(saved, user)

      topics = Topic.order(:id).hydrate(user)

      expect(topics.map(&:headline)).to eq([voted, hidden, saved])
      expect(topics.map(&:current_upvoted?)).to eq([true, false, false])
      expect(topics.map(&:is_hidden_by_cur_user)).to eq([false, true, false])
      expect(topics.map(&:is_saved_by_cur_user)).to eq([false, false, true])
    end

    it "hides and saves a topic and each of its stories when the user hid or saved a story before its merge" do
      user = create(:user)
      headline, hidden, saved = create_list(:story, 3)
      HiddenStory.hide_story_for_user(hidden, user)
      SavedStory.save_story_for_user(saved, user)
      [hidden, saved].each { headline.topic.merge!(it) }

      topic = Topic.hydrate(user).sole
      stories = Story.hydrate(user)

      expect(topic).to have_attributes(headline:, is_hidden_by_cur_user: true, is_saved_by_cur_user: true)
      expect(stories.map(&:is_hidden_by_cur_user)).to eq([true, true, true])
      expect(stories.map(&:is_saved_by_cur_user)).to eq([true, true, true])
    end
  end
end
