# Originally Lobsters only tracked Domains, then later I added Origins to handle Domains with
# multiple authors (github, medium, etc). I should've moved all the ban data over to Origin and
# stripped Domain down to just 'identifier', and domains that don't have identifiers don't need
# records at all. This has caused a fair amount of code duplication and brittle code.
class Domain < ApplicationRecord
  has_many :stories

  include Token

  validates :domain_name, presence: true, length: {maximum: 255}, uniqueness: {case_sensitive: false}
  validates :selector, length: {maximum: 255}
  validates :replacement, length: {maximum: 255}
  validates :stories_count, numericality: {only_integer: true, greater_than_or_equal_to: 0}, presence: true

  validate :valid_selector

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

  def self./(domain_name)
    find_by! domain_name:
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
      .or(Origin.where(identifier: domain_name))
      .or(Origin.where("identifier LIKE ? ESCAPE '!'", "#{Origin.sanitize_sql_like(domain_name, "!")}/%"))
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
      domain_name
    end.downcase
  end

  def find_or_create_origin(url)
    origin = Origin.find_or_initialize_by(identifier: origin_identifier(url))
    return origin if origin.persisted?

    # unpersisted means invalid: raced another request, or an unusable identifier like too long
    origin.save ? origin : Origin.find_by(identifier: origin.identifier)
  rescue ActiveRecord::RecordNotUnique
    Origin.find_by(identifier: origin.identifier)
  end

  def ban
    Origin.ban_of(domain_name)
  end

  def n_submitters
    stories.count("distinct user_id")
  end

  def to_param
    domain_name
  end
end
