# A Domain splits URLs into multiple Origins (github.com -> github.com/alice)
# or joins them (alice.github.io -> github.com/alice). Most domain names don't
# have one and are a single Origin.
class Domain < ApplicationRecord
  include Token

  has_many :origins, primary_key: :domain_name, foreign_key: :domain_name, inverse_of: :domain

  validates :domain_name, presence: true, length: {maximum: 255}, uniqueness: {case_sensitive: false}
  validates :selector, presence: true, length: {maximum: 255}
  validates :replacement, presence: true, length: {maximum: 255}

  validate :valid_selector
  validate :names_valid_origins

  after_destroy :refresh_origins!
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

  def names_valid_origins
    return if errors.any?
    return unless selector_changed? || replacement_changed?

    stories.pluck(:url).each do |url|
      identifier = rewrite(url)
      next if identifier.nil? || Origin.valid_identifier?(identifier)

      errors.add(:replacement, "turns #{url} into \"#{identifier}\", which is not a valid domain + path")
      break
    end
  end

  def self./(domain_name)
    find_by! domain_name:
  end

  def self.for(domain_name)
    where(domain_name: suffixes(domain_name)).order(Arel.sql("length(domain_name) desc")).first
  end

  def self.suffixes(domain_name)
    # alice.github.io -> [alice.github.io, github.io, io]
    parts = domain_name.split(".")
    parts.each_index.map { parts[it..].join(".") }
  end

  def selector=(s)
    super if s.blank?
    s = s.strip
    s = "\\A#{s}" unless s.starts_with?("\\A")
    s = "#{s}\\z" unless s.ends_with?("\\z")
    super
  end

  def replacement=(r)
    super(r.to_s.strip)
  end

  def selector_regexp
    Regexp.new(selector, Regexp::IGNORECASE, timeout: 0.1)
  end

  def stories
    Story.where(domain_name:)
      .or(Story.where(
        "stories.domain_name LIKE ? ESCAPE '!'",
        "%.#{Domain.sanitize_sql_like(domain_name, "!")}"
      ))
  end

  def update_origins
    return unless saved_change_to_selector? || saved_change_to_replacement?
    refresh_origins!
  end

  def refresh_origins!
    affected = Set.new
    stories.find_each do |story|
      origin = Origin.for(story.url)
      next if origin.new_record? && !origin.save
      next if origin.id == story.origin_id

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
  # github.com/ -> nil (no match)
  # github.com/foo -> nil if the replacement is a mistake like \1, "foo" isn't a valid identifier
  def origin_identifier(url)
    identifier = rewrite(url)
    identifier if identifier && Origin.valid_identifier?(identifier)
  end

  def ban
    Origin.ban_of(domain_name)
  end

  # banned Origins whose URLs this Domain, saved or not, moves to an Origin that isn't banned:
  # {Origin => current_identifier}
  def lapsed_bans
    named = origins.banned
    joined = Origin.banned.where(id: stories.select(:origin_id))
    # github.io takes back alice.github.io's urls
    rewriter = marked_for_destruction? ? Domain.where.not(id:).for(domain_name) : self

    named.or(joined).filter_map { |origin|
      urls = covers?(origin.domain_name) ? ["https://#{origin.identifier}"] : origin.stories.pluck(:url)
      now = urls.filter_map { |url|
        url_domain = Utils.domain_name_of(url)
        next if !covers?(url_domain)

        identifier = rewriter&.origin_identifier(url) || url_domain
        identifier if !identifier.casecmp?(origin.identifier) && !Origin.ban_of(identifier, url_domain)
      }.first
      [origin, now] if now
    }.to_h
  rescue RegexpError
    {}
  end

  def to_param
    domain_name
  end

  private

  def rewrite(url)
    return if selector.blank? || replacement.blank?
    url.sub(selector_regexp, replacement).downcase if url.match?(selector_regexp)
  end

  # github.io covers alice.github.io, unless there's a Domain alice.github.io
  def covers?(name)
    Domain.suffixes(name).include?(domain_name.downcase) &&
      domain_name.length >= Domain.for(name)&.domain_name.to_s.length
  end
end
