class CleanStoryUrls < ActiveRecord::Migration[8.1]
  EDGES = /\A[[:space:]\p{Cf}]+|[[:space:]\p{Cf}]+\z/

  def up
    @admin = User.where(is_admin: true).first
    last_message_id = Message.maximum(:id).to_i

    Story.where("trim(url) GLOB '* ([0-9][0-9][0-9][0-9])'").pluck(:id, :url, :title).each do |id, url, title|
      year = url[/\((\d{4})\)\s*\z/]
      new_title = "#{title.strip} #{year.strip}"
      new_title = title if title.match?(/\(\d{4}\)\s*\z/) || new_title.length > Story::TITLE_MAX_LENGTH

      edit id, url, url.sub(/\s+\(\d{4}\)\s*\z/, ""), title, new_title, "Moving year from url to title."
    end

    Story.where("url != trim(url, ?)", "\t\n\v\f\r \u00A0\u200B\uFEFF").pluck(:id, :url, :title).each do |id, url, title|
      edit id, url, url.gsub(EDGES, ""), title, title, "Removed whitespace characters."
    end

    Story.where.not(url: "").pluck(:id, :url, :title).each do |id, url, title|
      next if url.match?(Utils::URL_RE)

      host, rest = url.match(/\A(https?:\/\/[^\/?#]*)(.*)\z/im)&.captures
      next if host.nil?
      encoded = host + rest.gsub(/[^\w.~:\/?#\[\]@!$&'()*+,;=%-]|[^\x00-\x7F]/) { it.bytes.map { |b| "%%%02X" % b }.join }
      next unless encoded.match?(Utils::URL_RE)

      edit id, url, encoded, title, title, "Percenting characters that should've been encoded."
    end

    # kludge, NotifyMessageJob would email
    Message.where(id: (last_message_id + 1)..).find_each do |message|
      Notification.create!(user_id: message.recipient_user_id, notifiable: message)
    end
  end

  def edit(id, url, new_url, title, new_title, reason)
    normalized_url = new_url.empty? ? nil : Utils.normalize(new_url)
    # skip Story validations and callbacks, which would log + rebuild links (so ready to be done with AR)
    Story.where(id:).update_all(url: new_url, normalized_url:, title: new_title)

    action = new_url.empty? ? "blanked url from #{url.inspect}" : "changed url from #{url.inspect} to #{new_url.inspect}"
    action += ", changed title from #{title.inspect} to #{new_title.inspect}" if new_title != title
    Moderation.create!(story_id: id, moderator: @admin, action:, reason:)

    Link.where(from_story_id: id, url: [url, url.strip]).update_all(url: new_url, normalized_url:, title: new_title) if new_url.present?
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
