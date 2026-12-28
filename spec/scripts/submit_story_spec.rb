require "rails_helper"
require_relative "../../script/submit_story"

describe SubmitStory do
  let(:user) { create(:user) }
  let(:url) { "https://example.com/post" }

  def submit(**options)
    SubmitStory.new(username: user.username, tags: ["tag1"], **options).call
  end

  it "submits a link" do
    story = nil
    expect { story = submit(url:, title: "A post", tags: ["tag1", "tag2"], author: true) }
      .to have_enqueued_job(CreateStoryCardJob).and have_enqueued_job(SendWebmentionJob)

    story = Story.find(story.id)
    expect(story).to have_attributes(user:, url:, title: "A post", user_is_author: true, score: 1)
    expect(story.tags.map(&:tag)).to contain_exactly("tag1", "tag2")
  end

  it "submits text" do
    expect(submit(title: "A question", text: "Well?").reload.description).to eq("Well?")
  end

  it "fetches the title and canonical url" do
    allow_any_instance_of(Story).to receive(:fetched_attributes)
      .and_return({title: "Fetched", url: "https://example.com/canonical"})
    expect(submit(url:)).to have_attributes(title: "Fetched", url: "https://example.com/canonical")
  end

  it "asks for a title if it can't fetch one" do
    allow_any_instance_of(Story).to receive(:fetched_attributes).and_return({title: "", url:})
    expect { submit(url:) }.to raise_error(SubmitStory::Rejected, /add a --title/)
  end

  it "doesn't save or send anything on a dry run" do
    new_user = create(:user, :new)
    expect {
      expect(submit(url:, title: "A post", dry_run: true)).to be_new_record
      expect { submit(username: new_user.username, url: "https://unseen.example/", title: "A post", dry_run: true) }
        .to raise_error(SubmitStory::Rejected, /unseen domain/)
    }.to_not change { [Story.count, ModMail.count] }
  end

  describe "rejections" do
    def expect_rejection(message, **options)
      expect {
        expect { submit(url:, title: "A post", **options) }.to raise_error(SubmitStory::Rejected, message)
      }.to_not change(Story, :count)
    end

    it "rejects users who can't submit" do
      expect_rejection(/no user/, username: "nobody-here")
      expect_rejection(/banned or deactivated/, username: create(:user, :banned).username)
      expect_rejection(/not allowed/, username: create(:user, karma: -5).username)
    end

    it "rejects tags the user can't use" do
      create(:tag, tag: "retired", active: false)
      create(:tag, tag: "modsonly", privileged: true)
      expect_rejection(/Unknown or inactive tag\(s\): nope, retired/, tags: ["tag1", "nope", "retired"])
      expect_rejection(/can't use tag\(s\): modsonly/, tags: ["modsonly"])
    end

    it "rejects banned domains, like the web form" do
      create(:user, :inactive) # leaves the ModNote
      create(:origin, :banned, identifier: "spam.example")
      expect_rejection(/banned origin/, url: "https://spam.example/post")
    end

    it "rejects recent duplicates and links to the original" do
      original = create(:story, url:)
      expect_rejection(/#{original.short_id}/)
    end
  end

  it "requires a comment to resubmit an older story" do
    create(:story, url:, created_at: 2.years.ago)
    expect { submit(url:, title: "A post") }.to raise_error(SubmitStory::Rejected, /add a --comment/)

    story = submit(url:, title: "A post", comment: "There's an update")
    expect(story.comments.reload.map(&:comment)).to eq(["There's an update"])
  end

  describe ".parse" do
    it "parses options" do
      expect(SubmitStory.parse(%w[--user alice --tags a,b --url https://example.com --author]))
        .to eq(username: "alice", tags: ["a", "b"], url: "https://example.com", author: true)
    end

    it "requires a user, tags, and something to submit" do
      [%w[--tags a --url u], %w[--user a --url u], %w[--user a --tags a --title t], %w[--user a --tags a --text t]].each do |argv|
        expect { SubmitStory.parse(argv) }.to raise_error(OptionParser::MissingArgument)
      end
    end
  end
end
