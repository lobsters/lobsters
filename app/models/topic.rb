class Topic < ApplicationRecord
  belongs_to :headline, class_name: "Story"
  has_many :stories, dependent: :restrict_with_exception

  validates :headline_id, uniqueness: true

  def self.hotness_for(score:, tags_hotness_mod:, link_from_author:, comment_points:, merged_score:, created_at:)
    # take each tag's hotness modifier into effect, and give a slight bump to
    # stories submitted by the author
    base = tags_hotness_mod + (link_from_author ? 0.25 : 0.0)

    # give the topic's comment votes some weight
    cpoints = (base < 0) ? 0 : comment_points.to_f * 0.5

    # mix in the scores of the merged stories
    cpoints += merged_score.to_f

    # if a story has many comments but few votes, it's probably a bad story, so
    # cap the comment points at the number of upvotes
    cpoints = [score, cpoints].min

    # don't immediately kill stories at 0 by bumping up score by one
    order = Math.log([(score + 1).abs + cpoints, 1].max, 10)
    sign = score <=> 0

    -((order * sign) + base + (created_at.to_f / Story::HOTNESS_WINDOW)).round(7)
  end

  def self.find_by_short_id(short_id)
    short_id = short_id.short_id if short_id.respond_to? :short_id
    Topic.joins(:stories).where(stories: {short_id: short_id}).first
  end

  def bust_comment_redirect_cache(*stories)
    CommentRedirectCache.delete(Comment.where(story: stories).pluck(:short_id))
  end

  def stories_headline_first
    stories.order(Story.arel_table[:id].not_eq(headline_id), :id)
  end

  def single?
    stories_count == 1
  end

  def multi?
    stories_count > 1
  end

  def merge!(story)
    transaction do
      if headline_id == story.id
        story.validate
        story.errors.add(:merge_story_short_id, "id cannot be itself.")
        raise ActiveRecord::RecordInvalid, story
      end
      next story.save! if id == story.topic_id

      was_headline = !story.subhead?
      moved = was_headline ? story.topic.stories.excluding(story).order(:id).to_a : []
      moved.each do
        next if it.update(topic: self)

        story.errors.add(:base, "Story #{it.short_id} of its topic is invalid: #{it.errors.full_messages.to_sentence}")
        raise ActiveRecord::RecordInvalid, story
      end
      left = take(story, merged_into_action)
      was_headline ? left.destroy! : left.update_cached_columns
      bust_comment_redirect_cache(story, *moved)
      if story.editor
        moved.each { Moderation.create!(story: it, moderator: story.editor, action: merged_into_action, reason: story.moderation_reason) }
      end
    end
  end

  def unmerge!(story)
    transaction do
      next story.save! unless story.subhead?

      Topic.new(headline: story).take(story, "unmerged from another story")
      update_cached_columns
      bust_comment_redirect_cache(story)
    end
  end

  def merged_into_action
    "merged into #{headline.short_id} (#{headline.title})"
  end

  def take(story, action)
    left = story.topic
    save! if new_record?
    story.topic = self
    story.topic_change_action = action
    story.save!
    left
  ensure
    story.topic_change_action = nil
  end

  def update_cached_columns
    update_query = <<~SQL
      UPDATE topics SET
        stories_count = (SELECT count(*) FROM stories WHERE stories.topic_id = topics.id),
        comments_count = (
          SELECT count(*) FROM comments
          WHERE comments.story_id IN (SELECT id FROM stories WHERE stories.topic_id = topics.id)
            AND comments.is_deleted = false AND comments.is_moderated = false
        ),
        last_comment_at = (
          SELECT max(comments.created_at) FROM comments
          WHERE comments.story_id IN (SELECT id FROM stories WHERE stories.topic_id = topics.id)
        ),
        hotness = hotness_for(
          headline.score,
          (
            SELECT coalesce(sum(tags.hotness_mod), 0.0) FROM taggings JOIN tags ON tags.id = taggings.tag_id
            WHERE taggings.story_id = headline.id
          ),
          headline.user_is_author AND coalesce(headline.url, '') != '',
          (
            SELECT coalesce(sum(comments.score + 1), 0) FROM comments
            WHERE comments.story_id IN (SELECT id FROM stories WHERE stories.topic_id = topics.id)
              AND comments.user_id != headline.user_id
          ),
          (
            SELECT coalesce(sum(stories.score), 0) FROM stories
            WHERE stories.topic_id = topics.id AND stories.id != headline.id
          ),
          headline.created_at
        )
      FROM stories AS headline
      WHERE topics.id = ? AND headline.id = topics.headline_id
      RETURNING topics.stories_count, topics.comments_count, topics.last_comment_at, topics.hotness
    SQL
    updated = Topic.connection.exec_query(update_query, "Topic Recalculate", [id]).first or return
    assign_attributes(updated)
    clear_attribute_changes(updated.keys)
    headline.update_columns(hotness:, last_comment_at:)
  end
end
