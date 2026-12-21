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
      arel_table[:id].in(Topic.hidden_by(user).select(:id).arel).as("is_hidden_by_cur_user"),
      arel_table[:id].in(Topic.saved_by(user).select(:id).arel).as("is_saved_by_cur_user")
    )
  }
  scope :not_hidden_by, ->(user) {
    user ? where.not(id: Topic.hidden_by(user).select(:id)) : all
  }
  scope :hidden_by, ->(user) {
    user ? where(id: Story.where(id: HiddenStory.by(user).select(:story_id)).select(:topic_id)) : none
  }
  scope :saved_by, ->(user) {
    user ? where(id: Story.where(id: SavedStory.by(user).select(:story_id)).select(:topic_id)) : none
  }
  scope :front_page, -> { hottest.limit(Story::PER_PAGE) }
  scope :hottest, ->(user = nil, exclude_tags = nil) {
    base_in_index_order(user).not_hidden_by(user)
      .merge(Story.filter_tags(exclude_tags || []).positive_ranked)
      .order(:hotness)
  }
  scope :active, ->(user, exclude_tags = []) {
    base_in_index_order(user).not_hidden_by(user)
      .merge(Story.filter_tags(exclude_tags))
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
    base(user).hidden_by(user).merge(Story.filter_tags(exclude_tags || [])).order(:hotness)
  }
  scope :saved, ->(user, exclude_tags = []) {
    base(user).saved_by(user).merge(Story.filter_tags(exclude_tags)).order(:hotness)
  }
  scope :to_mastodon, -> {
    hottest(nil, Tag.where(tag: "meta").ids)
      .merge(Story.where(mastodon_id: nil, score: 2.., created_at: 2.days.ago..))
      .limit(10)
  }

  def self./(short_id)
    find_by_short_id! short_id:
  end

  def self.find_by_short_id(short_id)
    short_id = short_id.short_id if short_id.respond_to? :short_id
    Topic.joins(:stories).where(stories: {short_id: short_id}).first
  end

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

  def self.update_cached_columns
    # do the front page first
    Topic.order(id: :desc).limit(100).each(&:update_cached_columns)
    Topic.find_in_batches do |group|
      sleep 2
      group.each(&:update_cached_columns)
    end
    true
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

  def hidden_by?(user)
    HiddenStory.by(user).exists?(story: stories)
  end

  def hiders
    User.where(id: HiddenStory.where(story: stories).select(:user_id))
  end

  def hider_count
    @hider_count ||= hiders.count
  end

  def saved_by?(user)
    SavedStory.by(user).exists?(story: stories)
  end

  def unhide_for(user)
    flags = Vote.where(story: stories, user:, comment: nil, vote: -1)
    unflagged = stories.where(id: flags.select(:story_id)).to_a
    flags.delete_all
    HiddenStory.where(story: stories, user:).delete_all
    unflagged.each { it.update_score_and_recalculate! }
  end

  def unsave_for(user)
    SavedStory.where(story: stories, user:).delete_all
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
      copy_user_rows_to(story)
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

  def copy_user_rows_to(story)
    [HiddenStory, SavedStory].each do |model|
      rows = model.where(story_id: stories.select(:id))
        .where.not(user_id: model.where(story_id: story.id).select(:user_id))
        .distinct.pluck(:user_id)
        .map { model.new(user_id: it, story_id: story.id).slice(:user_id, :story_id, :token) }
      model.insert_all!(rows) if rows.any?
    end

    newest = "(SELECT max(theirs.updated_at) FROM read_ribbons theirs " \
      "WHERE theirs.user_id = read_ribbons.user_id AND theirs.story_id IN (#{stories.select(:id).to_sql}))"
    ReadRibbon.where(story:).where("updated_at < #{newest}").update_all("updated_at = #{newest}")
    rows = ReadRibbon.where(story_id: stories.select(:id))
      .where.not(user_id: ReadRibbon.where(story:).select(:user_id))
      .group(:user_id).maximum(:updated_at)
      .map { |user_id, updated_at| {user_id:, story_id: story.id, updated_at:} }
    ReadRibbon.insert_all!(rows) if rows.any?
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
