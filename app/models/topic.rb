class Topic < ApplicationRecord
  belongs_to :headline, class_name: "Story"
  has_many :stories, dependent: :restrict_with_exception

  validates :headline_id, uniqueness: true

  attribute :current_vote, :integer
  attribute :current_vote_reason, :string
  attribute :is_hidden_by_cur_user, :boolean, default: false
  attribute :is_saved_by_cur_user, :boolean, default: false

  scope :base, ->(user) { joins(:headline).merge(Story.visible_to(user)).preload(:headline) }
  # For a list in the order of an indexed topics column: CROSS JOIN makes SQLite walk that index
  # and reach each headline story by primary key. Without it the planner sorts every topic.
  scope :base_in_index_order, ->(user) {
    joins("CROSS JOIN stories ON stories.id = topics.headline_id").merge(Story.visible_to(user)).preload(:headline)
  }
  scope :for_presentation, ->(user) {
    preload(headline: [:story_text, *Story.for_presentation.includes_values, *Story.mod_preload?(user).preload_values])
  }
  scope :hydrate, ->(user) {
    next all unless user

    vote = Vote.where("votes.story_id = topics.headline_id").where(user:, comment_id: nil)
    select(
      arel_table[Arel.star],
      vote.select(:vote).arel.as("current_vote"),
      vote.select(:reason).arel.as("current_vote_reason"),
      HiddenStory.by(user).where("hidden_stories.story_id = topics.headline_id").arel.exists.as("is_hidden_by_cur_user"),
      SavedStory.by(user).where("saved_stories.story_id = topics.headline_id").arel.exists.as("is_saved_by_cur_user")
    )
  }
  scope :not_hidden_by, ->(user) { merge(Story.not_hidden_by(user)) }
  scope :front_page, -> { hottest.limit(Story::PER_PAGE) }
  scope :hottest, ->(user = nil, exclude_tags = nil) {
    base_in_index_order(user)
      .merge(Story.not_hidden_by(user).filter_tags(exclude_tags || []).positive_ranked)
      .order(:hotness)
  }
  scope :active, ->(user, exclude_tags = []) {
    base_in_index_order(user)
      .merge(Story.not_hidden_by(user).filter_tags(exclude_tags))
      .order(last_comment_at: :desc)
  }
  scope :tagged, ->(user, tags) {
    base(user).not_hidden_by(user).merge(
      Story.positive_ranked
        .where(Tagging.where("story_id = stories.id").where(tag_id: tags).arel.exists)
        .order(created_at: :desc)
    )
  }
  scope :categories, ->(user, categories) {
    base(user).not_hidden_by(user).merge(
      Story.positive_ranked
        .where(
          Tagging.joins(:tag)
            .where("story_id = stories.id")
            .where(tag: {category_id: categories})
            .arel.exists
        )
        .order(created_at: :desc)
    )
  }
  scope :top, ->(user, length, exclude_tags = nil) {
    raise ArgumentError, "Invalid interval" unless IntervalHelper::TIME_INTERVALS.value?(length[:intv].capitalize)

    base(user).not_hidden_by(user).merge(
      Story.where("stories.created_at >= datetime('now', ?)", "-#{length[:dur]} #{length[:intv].upcase}")
        .filter_tags(exclude_tags || [])
    )
      .order(score: :desc, headline_id: :desc)
  }
  scope :hidden, ->(user, exclude_tags = nil) {
    base(user).merge(Story.hidden_by(user).filter_tags(exclude_tags || [])).order(:hotness)
  }
  scope :saved, ->(user, exclude_tags = []) {
    base(user).merge(Story.saved_by(user).filter_tags(exclude_tags)).order(:hotness)
  }
  scope :to_mastodon, -> {
    hottest(nil, Tag.where(tag: "meta").ids)
      .merge(Story.where(mastodon_id: nil, score: 2.., created_at: 2.days.ago..))
      .limit(10)
  }

  def self.hotness_for(score:, tags_hotness_mod:, link_from_author:, comment_points:, created_at:)
    # take each tag's hotness modifier into effect, and give a slight bump to
    # stories submitted by the author
    base = tags_hotness_mod + (link_from_author ? 0.25 : 0.0)

    # give the topic's comment votes some weight
    cpoints = (base < 0) ? 0 : comment_points.to_f * 0.5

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

  def bust_comment_redirect_cache(*changed)
    changed = stories if changed.any? { it.id == headline_id }
    CommentRedirectCache.delete(Comment.where(story: changed).pluck(:short_id))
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

  def headline
    super&.tap { it.association(:topic).target ||= self }
  end

  def current_flagged?
    current_vote == -1
  end

  def current_upvoted?
    current_vote == 1
  end

  def as_json(options = {})
    headline.as_json(options).merge(score:, comment_count: comments_count)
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
        score = counted.score,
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
          counted.score,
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
          headline.created_at
        )
      FROM stories AS headline, (
        SELECT coalesce(sum(point), 0) AS score FROM (#{
          Vote.joins(:story).counted
            .where(stories: {topic_id: id}).group("votes.user_id").select("max(votes.vote) AS point").to_sql
        })
      ) AS counted
      WHERE topics.id = ? AND headline.id = topics.headline_id
      RETURNING topics.score, topics.stories_count, topics.comments_count, topics.last_comment_at, topics.hotness
    SQL
    updated = Topic.connection.exec_query(update_query, "Topic Recalculate", [id]).first or return
    assign_attributes(updated)
    clear_attribute_changes(updated.keys)
  end
end
