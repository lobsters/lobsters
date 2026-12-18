# Originally Lobsters only tracked Domains, then later I added Origins to handle Domains with
# multiple authors (github, medium, etc). I should've moved all the ban data over to Origin and
# stripped Domain down to just 'identifier', and domains that don't have identifiers don't need
# records at all. This has caused a fair amount of code duplication and brittle code.
class Domain < ApplicationRecord
  has_many :stories
  belongs_to :banned_by_user,
    class_name: "User",
    inverse_of: false,
    optional: true
  has_one :moderation, dependent: :restrict_with_exception

  include Token

  validates :banned_reason, length: {maximum: 200}
  validates :domain, presence: true, length: {maximum: 255}, uniqueness: {case_sensitive: false}
  validates :selector, length: {maximum: 255}
  validates :replacement, length: {maximum: 255}
  validates :stories_count, numericality: {only_integer: true, greater_than_or_equal_to: 0}, presence: true

  validate :valid_selector
  validate :banned_at_and_reason_set_together

  after_save :update_origins

  def valid_selector
    return if selector.nil?

    if selector.include? "\n"
      errors.add(:selector, "no newlines")
      return
    end

    selector_regexp
  rescue RegexpError => e
    errors.add(:selector, "is an invalid Regexp: #{e.message}")
  end

  def self./(domain)
    find_by! domain:
  end

  def selector=(s)
    s = s.strip
    s = "\\A#{s}" unless s.starts_with?("\\A")
    s = "#{s}\\z" unless s.ends_with?("\\z")
    super
  end

  def selector_regexp
    Regexp.new(selector, Regexp::IGNORECASE, timeout: 0.1)
  end

  def origins
    Origin.where(id: stories.select(:origin_id))
      .or(Origin.where(identifier: domain))
      .or(Origin.where("identifier LIKE ? ESCAPE '!'", "#{Origin.sanitize_sql_like(domain, "!")}/%"))
  end

  def update_origins
    return unless saved_change_to_selector? || saved_change_to_replacement?
    refresh_origins!
  end

  def refresh_origins!
    affected = origins.ids.to_set
    stories.find_each do |story|
      origin = find_or_create_origin(story.url)
      next if !origin

      # update_column skips the counter_cache, so the loop below resets stories_count
      affected << story.origin_id << origin.id
      story.update_column(:origin_id, origin.id)
    end

    Origin.where(id: affected).find_each do |origin|
      Origin.reset_counters(origin.id, :stories)
      oldest = origin.stories.minimum(:created_at)
      origin.update_column(:created_at, oldest) if oldest
    end
  end

  # github.com/foo -> github.com/foo
  # github.com/foo/bar -> github.com/foo
  def origin_identifier(url)
    if selector.present? && replacement.present? && url.match?(selector_regexp)
      url.sub(selector_regexp, replacement)
    else
      # without a rule or a match the identifier is the bare domain (handles root + partial regexps)
      domain
    end.downcase
  end

  def find_or_initialize_origin(url)
    Origin.find_or_initialize_by(identifier: origin_identifier(url))
  end

  def find_or_create_origin(url)
    origin = find_or_initialize_origin(url)
    return origin if origin.persisted?

    # unpersisted means invalid: raced another request, or an unusable identifier like too long
    origin.save ? origin : Origin.find_by(identifier: origin.identifier)
  rescue ActiveRecord::RecordNotUnique
    Origin.find_by(identifier: origin.identifier)
  end

  def ban_by_user_for_reason!(banner, reason)
    self.banned_at = Time.current
    self.banned_by_user_id = banner.id
    self.banned_reason = reason
    save!

    m = Moderation.new
    m.moderator_user_id = banner.id
    m.domain = self
    m.action = "Banned"
    m.reason = reason
    m.save!
  end

  def unban_by_user_for_reason!(banner, reason)
    self.banned_at = nil
    self.banned_by_user_id = nil
    self.banned_reason = nil
    save!

    m = Moderation.new
    m.moderator_user_id = banner.id
    m.domain = self
    m.action = "Unbanned"
    m.reason = reason
    m.save!
  end

  def banned?
    banned_at?
  end

  def n_submitters
    stories.count("distinct user_id")
  end

  def to_param
    domain
  end

  def banned_at_and_reason_set_together
    if banned_at.present? != banned_reason.present?
      errors.add(:base, "A reason is required to ban.")
    end
  end
end
