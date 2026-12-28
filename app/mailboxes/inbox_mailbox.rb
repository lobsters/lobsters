class InboxMailbox < ApplicationMailbox
  before_processing :required_info

  def process
    c = Comment.new(user: sending_user, comment: @decoded, is_from_email: true)
    if parent.is_a?(Comment)
      c.story_id = parent.story_id
      c.parent_comment_id = parent.id
    else
      c.story_id = parent.id
    end

    # If we fail to parse the comment, just throw an exception.
    c.save!

    # same as CommentsController#create
    c.parent_comment&.update_column(:last_reply_at, Time.current)
    NotifyCommentJob.perform_later(c)
  end

  private

  def parent
    return @parent if @parent

    # Emails In-Reply-To formatted like
    # story.<short_id>.<timestamp of story creation>@<app domain>
    # We throw away the timestamp, since we only care about the short ID.
    irt = mail.in_reply_to.to_s.gsub(/[^A-Za-z0-9@.]/, "")

    if (m = irt.match(/^comment\.([^.]+)\.\d+@/))
      @parent = Comment.where(short_id: m[1]).first
    elsif (m = irt.match(/^story\.([^.]+)\.\d+@/))
      @parent = Story.where(short_id: m[1]).first
    end

    @parent
  end

  def required_info
    return bounced! if from_auto_responder?

    part = mail.multipart? ? mail.text_part : mail
    body = part.decoded if part && [nil, "text/plain"].include?(part.mime_type)

    # .delcoded replaces invalid bytes with U+FFFD and I'd rather bounce than debug conversion to utf8
    body = body.to_s.dup.force_encoding(Encoding::UTF_8)
    return bounced! if !body.valid_encoding? || body.include?("\uFFFD")

    @decoded = tidy(body.gsub("\r\n", "\n"))
    if @decoded == "" || sending_user.nil? || parent.nil?
      # We could email the user about the bounce, but that doesn't seem
      # to align with current behaviour.
      bounced!
    end
  end

  # https://www.rfc-editor.org/rfc/rfc3834#section-5
  # https://stackoverflow.com/a/14320010
  def from_auto_responder?
    auto_submitted = mail["Auto-Submitted"].to_s.downcase[/[a-z-]+/]

    mail["X-Autorespond"].present? ||
      mail["X-Autoreply"].present? ||
      %w[auto_reply bulk junk].include?(mail["Precedence"].to_s.strip.downcase) ||
      %w[auto_reply bulk junk].include?(mail["X-Precedence"].to_s.strip.downcase) ||
      auto_submitted.present? && auto_submitted != "no" ||
      mail["Return-Path"]&.unparsed_value.to_s.strip == "<>" ||
      mail["Return-Path"]&.unparsed_value.to_s.match?(/no.?reply/) ||
      mail.mime_type == "multipart/report"
  end

  def user_token
    (Array.new(mail.to).find { |e| e =~ /^#{Rails.application.shortname}-/ } || "")[/-([^@]*)@/, 1]
  end

  def sending_user
    return @sending_user if @sending_user

    if (user = User.find_by(mailing_list_token: user_token)) &&
        user.is_active?
      @sending_user = user
      user
    end
  end

  def tidy(body)
    body.gsub(/^-- \n.+\z/m, "")                # sig
      .gsub(/^(On|on|at) .*\n\n?(>.*\n)+/m, "") # top-posting
      .strip
  end
end
