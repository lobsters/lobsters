class Vote < ApplicationRecord
  belongs_to :user
  belongs_to :story
  belongs_to :comment, optional: true

  normalizes :reason, with: ->(r) { r.to_s }, apply_to_nil: true

  # for comment_vote_summaries
  attribute :count, :integer
  attribute :usernames, :string

  validates :vote, presence: true, inclusion: {in: [1, -1]}
  validates :reason,
    length: {is: 1},
    allow_blank: true,
    presence: true
  validate :validate_flagger_hasnt_replied

  # ignore flags with comments; the + nudges SQLite off the comment_id index as all story votes have null comment_id
  scope :counted, -> {
    where("+votes.comment_id IS NULL").where(<<~SQL.squish)
      votes.vote = 1 OR NOT EXISTS (
        SELECT 1 FROM comments WHERE comments.user_id = votes.user_id AND comments.story_id = votes.story_id
      )
    SQL
  }

  scope :comments_flags, ->(comments, user = nil) {
    q = where(comment: comments, vote: -1)
    user ? q.where(user: user) : q.all
  }

  # don't forget to edit the explanations on /about
  COMMENT_REASONS = {
    "O" => "Off-topic",
    "M" => "Me-too",
    "T" => "Troll",
    "U" => "Unkind",
    "S" => "Spam",
    "" => "Cancel"
  }.freeze
  ALL_COMMENT_REASONS = COMMENT_REASONS.merge({
    "I" => "Incorrect"
  }).freeze

  # don't forget to edit the explanations on /about
  STORY_REASONS = {
    "O" => "Off-topic",
    "A" => "Already Posted",
    "B" => "Broken Link",
    "S" => "Spam",
    "" => "Cancel"
  }.freeze
  ALL_STORY_REASONS = STORY_REASONS.merge({
    "Q" => "Low Quality"
  }).freeze

  def on_story?
    comment_id.blank?
  end

  def reason_text
    if on_story?
      ALL_STORY_REASONS[reason]
    else
      ALL_COMMENT_REASONS[reason]
    end
  end

  def self.comment_vote_summaries(comment_ids)
    Vote
      .joins(:user)
      .select("comment_id, reason, count(1) as count, group_concat(username, ', ') as usernames")
      .where(comment_id: comment_ids)
      .where.not(reason: "")
      .group(:comment_id, :reason)
      .group_by(&:comment_id)
  end

  def self.votes_by_user_for_stories_hash(user, stories)
    votes = {}

    Vote.where(user_id: user, story_id: stories,
      comment_id: nil).find_each do |v|
      votes[v.story_id] = {vote: v.vote, reason: v.reason}
    end

    votes
  end

  def self.story_votes_by_user_for_story_ids_hash(user_id, story_ids)
    if story_ids.empty?
      {}
    else
      votes = where(
        user_id: user_id,
        comment_id: nil,
        story_id: story_ids
      )
      votes.each_with_object({}) do |v, memo|
        memo[v.story_id] = {vote: v.vote, reason: v.reason}
      end
    end
  end

  def self.comment_votes_by_user_for_comment_ids_hash(user_id, comment_ids)
    return {} if user_id.nil? || comment_ids.empty?

    votes = where(
      user_id: user_id,
      comment_id: comment_ids
    ).select(:comment_id, :vote, :reason)
    votes.each_with_object({}) do |v, memo|
      memo[v.comment_id] = {vote: v.vote, reason: v.reason}
    end
  end

  def self.on(vote:, user:, story: nil, comment: nil, reason: nil, update_counters: true)
    changed = transaction { record_vote(vote:, user:, story:, comment:, reason:, update_counters:) }
    (comment || story).update_score_and_recalculate! if changed && update_counters
  end

  # Returns whether the vote changed. Must run in a transaction: SQLite's are 'immediate', so
  # simultaneous requests can't both see that there's no vote yet and then both count one.
  def self.record_vote(vote:, user:, story:, comment:, reason:, update_counters:)
    new_vote = vote
    story_id = comment ? comment.story_id : story.id
    v = Vote.where(user_id: user.id, story_id: story_id,
      comment_id: comment&.id).first_or_initialize

    v.user = user
    v.story = comment ? comment.story : story

    return false if !v.new_record? && v.vote == new_vote # done if there's no change

    # score deltas when flags no longer affect scores
    # no vote  -> 1      1
    # flag -> 1          1
    # no vote  -> flag   0
    # flag -> no vote    0
    # 1  -> no vote     -1
    # 1  -> flag        -1
    score_delta = if new_vote == 1
      1
    elsif v.vote == 1
      -1
    else
      0
    end

    if new_vote == 0
      v.destroy!
    else
      v.vote = new_vote
      v.reason = reason
      v.save!
    end

    if update_counters
      t = comment || story
      if v.user_id != t.user_id
        User.update_counters t.user_id, karma: score_delta
      end
    end

    true
  end

  private_class_method :record_vote

  def validate_flagger_hasnt_replied
    if vote == -1 && comment_id && Comment.where(user_id: user_id, parent_comment_id: comment_id).exists?
      errors.add(:base, "You've already replied to the comment.")
    end
  end
end
