require "rails_helper"

RSpec.describe InboxMailbox, type: :mailbox do
  it "creates a comment on a story with a valid short id" do
    story = create(:story)
    user = create(:user)

    mail = Mail.new(
      from: user.email,
      to: "#{Rails.application.shortname}-#{user.mailing_list_token}@example.com",
      subject: "Test Comment on Story",
      in_reply_to: "story.#{story.short_id}.1@",
      body: "Testing"
    )

    mail_processed = process(mail)
    expect(mail_processed).to have_been_delivered
    story.reload
    expect(story.comments_count).to eq 1
  end

  it "creates a reply to a comment with a valid short id" do
    parent = create(:comment)
    user = create(:user)

    mail = Mail.new(
      from: user.email,
      to: "#{Rails.application.shortname}-#{user.mailing_list_token}@example.com",
      subject: "Test Comment on Comment",
      in_reply_to: "comment.#{parent.short_id}.1@",
      body: "Testing"
    )

    mail_processed = process(mail)
    expect(mail_processed).to have_been_delivered

    created_comment = Comment.where(parent_comment: parent)
    expect(created_comment).to exist
    expect(NotifyCommentJob).to have_been_enqueued.with(created_comment.first)
  end

  it "strips the quote from top-posting" do
    story = create(:story)
    user = create(:user)

    mail = Mail.new(
      from: user.email,
      to: "#{Rails.application.shortname}-#{user.mailing_list_token}@example.com",
      subject: "Test Comment on Story",
      in_reply_to: "story.#{story.short_id}.1@",
      body: <<~BODY
        test

        On 2025-11-20 some guy wrote:
        > quoted

        -- 
        Sent from my iPhone

      BODY
    )

    mail_processed = process(mail)
    comment = Comment.last
    expect(comment.comment).to_not include("quoted")
    expect(comment.comment).to_not include("iPhone")
  end

  it "posts replies" do
    story = create(:story)
    user = create(:user)
    raw = <<~MAIL.gsub("\n", "\r\n")
      From: #{user.email}
      To: #{Rails.application.shortname}-#{user.mailing_list_token}@example.com
      In-Reply-To: <story.#{story.short_id}.1@example.com>
      Subject: Re: a story
      Content-Type: text/plain; charset=utf-8
      Content-Transfer-Encoding: quoted-printable

      I didn=E2=80=99t know that, na=C3=AFvely.

      On Fri, Nov 27, 2026 at 8:02=E2=80=AFPM Someone <someone@example.com> wrote:

      > quoted

      --=20
      Sent from my advertisement
    MAIL

    process(raw)

    expect(story.comments.last.comment).to eq("I didn’t know that, naïvely.")
    expect(story.comments.last.comment).to_not include("Sent from my")
  end

  it "bounces replies that are not encoded corrrectly" do
    story = create(:story)
    user = create(:user)
    headers = "From: #{user.email}\r\nTo: #{Rails.application.shortname}-#{user.mailing_list_token}@example.com\r\n" \
      "In-Reply-To: <story.#{story.short_id}.1@example.com>\r\n"

    declared = process("#{headers}Content-Type: text/plain; charset=utf-8\r\n\r\nTest\xFFing\r\n".b)
    undeclared = process("#{headers}\r\nTest\xFFing\r\n".b)

    expect([declared, undeclared]).to all(have_bounced)
    expect(story.comments.count).to eq(0)
  end

  it "bounces an email with an invalid in-reply-to" do
    user = create(:user)

    user.update!(mailing_list_mode: 2)

    to = "#{Rails.application.shortname}-#{user.mailing_list_token}@example.com"
    irt = "invalid@"

    mail = Mail.new(
      from: user.email,
      to: to,
      subject: "Invalid irt",
      in_reply_to: irt,
      body: "Testing"
    )

    mail_processed = process(mail)
    expect(mail_processed).to have_bounced
  end

  it "bounces an email with an invalid user token" do
    to = "#{Rails.application.shortname}-invalid@example.com"

    mail = Mail.new(
      from: "invalid@example.com",
      to: to,
      subject: "Invalid user token",
      body: "Testing"
    )

    mail_processed = process(mail)
    expect(mail_processed).to have_bounced
  end

  it "bounces an email with an empty body" do
    story = create(:story)
    user = create(:user)

    user.update!(mailing_list_mode: 2)

    to = "#{Rails.application.shortname}-#{user.mailing_list_token}@example.com"
    irt = "story.#{story.short_id}.1@"

    mail = Mail.new(
      from: user.email,
      to: to,
      subject: "Test Comment on Story",
      in_reply_to: irt,
      body: ""
    )

    mail_processed = process(mail)
    expect(mail_processed).to have_bounced

    expect(story.comments_count).to eq 0
  end
end
