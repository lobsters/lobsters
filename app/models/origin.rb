# An Origin is who published a Story: usually a whole domain name (example.com),
# but sometimes only part (github.com/alice). The Domain model controls how
# Origins split and join across domain names (github.com/alice + alice.github.io).
class Origin < ApplicationRecord
  has_many :stories
  belongs_to :domain, primary_key: :domain_name, foreign_key: :domain_name, inverse_of: :origins, optional: true
  belongs_to :banned_by_user,
    class_name: "User",
    inverse_of: false,
    optional: true
  has_many :moderations, dependent: :restrict_with_exception

  validates :identifier, presence: true, length: {maximum: 255}, uniqueness: {case_sensitive: false}
  validates :stories_count, numericality: {only_integer: true, greater_than_or_equal_to: 0}, presence: true
  validates :banned_reason, length: {maximum: 200}
  validate :banned_at_and_reason_set_together
  validate :identifier_is_url

  include Token

  # weird that this isn't automatic for new records
  after_create { Origin.reset_counters(id, :stories) }

  scope :banned, -> { where.not(banned_at: nil) }

  def self.ban_of(*identifiers)
    banned.find_by(identifier: identifiers.flat_map { [it, it.split("/").first] }.uniq)
  end

  def self.for(url)
    domain_name = Utils.domain_name_of(url) or return
    find_or_initialize_by(identifier: Domain.for(domain_name)&.origin_identifier(url) || domain_name)
  end

  def self.valid_identifier?(identifier)
    identifier.length <= 255 && "https://#{identifier}".match?(Utils::URL_RE)
  end

  def self./(identifier)
    find_by! identifier:
  end

  def identifier=(s)
    super
    self.domain_name = Utils.domain_name_of("https://#{identifier}")
  end

  def ban_by_user_for_reason!(banner, reason)
    self.banned_at = Time.current
    self.banned_by_user_id = banner.id
    self.banned_reason = reason
    save!

    m = Moderation.new
    m.moderator_user_id = banner.id
    m.origin = self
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
    m.origin = self
    m.action = "Unbanned"
    m.reason = reason
    m.save!
  end

  def banned?
    banned_at?
  end

  def ban
    Origin.ban_of(identifier)
  end

  def domain_only?
    identifier.exclude?("/")
  end

  def term
    domain_only? ? "Domain" : "Origin"
  end

  def identifier_is_url
    errors.add(:identifier, "is not a valid url") unless Origin.valid_identifier?(identifier)
  end

  def banned_at_and_reason_set_together
    if banned_at.present? != banned_reason.present?
      errors.add(:base, "A reason is required to ban.")
    end
  end

  # if the domain selector changed, likely the identifier did,
  # eg medium.com/@alice -> medium.com/alice
  def current_identifier
    Origin.for("https://#{identifier}").identifier
  end

  def defunct?
    !banned? && stories_count.zero? && identifier != current_identifier
  end

  def n_submitters
    stories.count("distinct user_id")
  end

  def to_param
    identifier
  end
end
