require "rails_helper"

describe Story do
  it "should get a short id" do
    s = create(:story, title: "hello", url: "http://example.com/")

    expect(s.short_id).to match(/^\A[a-zA-Z0-9]{1,10}\z/)
  end

  it "has a limit on the markdown description field" do
    s = build(:story)
    s.markeddown_description = "Z" * 16_777_218

    s.valid?
    expect(s.errors[:markeddown_description]).to(
      eq(["is too long (maximum is 16777215 characters)"])
    )
  end

  it "stores absent urls as null" do
    story = create(:story, url: "", description: "text post")

    expect(story.reload.url).to be_nil
    expect(story.normalized_url).to be_nil
    expect(story.as_json[:url]).to be_nil
  end

  it "requires a url or a description" do
    expect { create(:story, title: "hello", url: "", description: "") }.to raise_error

    expect {
      create(:story, title: "hello", description: "hi", url: nil)
    }.to_not raise_error

    expect {
      create(:story, title: "hello", url: "http://ex.com/", description: nil)
    }.to_not raise_error
  end

  it "does not allow too-short titles" do
    expect { create(:story, title: "") }.to raise_error
    expect { create(:story, title: "hi") }.to raise_error
    expect { create(:story, title: "hello") }.to_not raise_error
  end

  it "does not allow too-long titles" do
    expect { create(:story, title: ("hello" * 100)) }.to raise_error
  end

  it "must have at least one tag" do
    s = Story.new(tags: [])
    s.valid?
    expect s.errors[:base].select { |e| e.include? "at least one" }.any?

    # passing an empty string to mirror the controller looking up tags by user input
    s = Story.new(tags: Tag.where(tag: ["", "tag1"]))
    s.valid?
    expect s.errors[:base].select { |e| e.include? "at least one" }.none?
  end

  it "removes redundant http port 80 and https port 443" do
    expect(Story.new(url: "http://example.com:80").url).to eq("http://example.com")
    expect(Story.new(url: "http://example.com:80/").url).to eq("http://example.com/")
    expect(Story.new(url: "https://example.com:443").url).to eq("https://example.com")
    expect(Story.new(url: "https://example.com:443/").url).to eq("https://example.com/")
  end

  it "removes utm_ tracking parameters" do
    expect(Story.new(url: "http://a.com?a=b").url).to eq("http://a.com?a=b")
    expect(Story.new(url: "http://a.com?utm_term=track&c=d").url).to eq("http://a.com?c=d")
    expect(Story.new(url: "http://a.com?a=b&utm_term=track&c=d").url).to eq("http://a.com?a=b&c=d")
    expect(Story.new(url: "http://a.com?linkId=track").url).to eq("http://a.com")
  end

  it "removes ref tracking parameter" do
    expect(Story.new(url: "http://a.com?ref=z.com").url).to eq("http://a.com")
    expect(Story.new(url: "http://a.com?ref=z.com&b=c").url).to eq("http://a.com?b=c")
    expect(Story.new(url: "http://a.com?b=c&ref=z.com&d=e").url).to eq("http://a.com?b=c&d=e")
  end

  it "checks for invalid urls" do
    expect(Story.new(url: "http://example.com").tap(&:valid?).errors[:url]).to be_empty

    expect(Story.new(url: "http://example/").tap(&:valid?).errors[:url]).to_not be_empty
    expect(Story.new(url: "ftp://example.com/").tap(&:valid?).errors[:url]).to_not be_empty
    expect(Story.new(url: "http://example.com:123/").tap(&:valid?).errors[:url]).to be_empty
  end

  it "checks for a previously posted story with same url" do
    expect(Story.count).to eq(0)

    create(:story, title: "flim flam", url: "http://example.com/")
    expect(Story.count).to eq(1)

    expect {
      create(:story, title: "flim flam 2", url: "http://example.com/")
    }.to raise_error

    expect(Story.count).to eq(1)

    expect {
      create(:story, title: "flim flam 2", url: "http://www.example.com/")
    }.to raise_error

    expect(Story.count).to eq(1)
  end

  it "cleans up whitespace and invisible characters in titles" do
    expect(Story.new(title: "Hello\u00A0World").title).to eq("Hello World")
    expect(Story.new(title: "Hello\u2003World").title).to eq("Hello World")
    expect(Story.new(title: "a\u200Bb\uFE0Fc\u{E0101}d").title).to eq("abcd")
    expect(Story.new(title: "\u1D173").title).to eq("\u1D173") # U+1D17 and a 3, not U+1D173
  end

  describe "editing in a different url" do
    let(:story) { create(:story, url: "https://example.com/innocuous") }

    before do
      create(:user, :inactive) # leaves the ModNote about banned origins
      create(:origin, :banned, identifier: "spam.example", banned_reason: "spam")
    end

    it "is vetted when the submitter does it" do
      story.editor = story.user
      story.url = "https://spam.example/post"
      expect(story).to_not be_valid
      expect(story.errors[:url]).to eq(["is from banned origin spam.example: spam"])
    end

    it "is allowed for moderators" do
      story.editor = create(:user, :moderator)
      story.url = "https://spam.example/post"
      expect(story).to be_valid
    end

    it "doesn't vet an unchanged url" do
      create(:origin, :banned, identifier: "banned-later.example")
      story.update_columns(url: "https://banned-later.example/post")
      expect(Story.find(story.id)).to be_valid
    end
  end

  it "doesn't send mod mail when previewing" do
    story = build(:story, url: "https://unseen.example/", user: create(:user, :new), previewing: true)
    expect { story.valid? }.to_not change(ModMail, :count)
    expect(story.errors[:url]).to_not be_empty
  end

  describe "check_not_banned_origin" do
    before { create(:user, :inactive) }

    let!(:medium) { create(:domain, :medium) }

    def url_errors(url)
      build(:story, url:).tap(&:valid?).errors[:url]
    end

    it "enforces bans of origins" do
      create(:origin, :banned, identifier: "medium.com/alice", banned_reason: "spam")

      story = build(:story, url: "https://medium.com/alice/post")
      expect(build(:story, url: "https://medium.com/bob/post")).to be_valid

      expect(story).not_to be_valid
      expect(story.errors[:url]).to eq(["is from banned origin medium.com/alice: spam"])
      expect(ModNote.last.note).to include("banned origin")
    end

    it "enforces bans of origins at the domain level" do
      create(:origin, :banned, identifier: "medium.com", banned_reason: "spam")
      refused = ["is from banned origin medium.com: spam"]

      expect(url_errors("https://medium.com/alice/post")).to eq(refused)
      expect(url_errors("https://medium.com/")).to eq(refused)
      expect(url_errors("https://www.medium.com/alice/post")).to eq(refused)
      expect(url_errors("https://subdomain.medium.com/post")).to eq([])
    end

    it "enforces bans when rules cross hostnames" do
      create(:domain, domain_name: "alice.github.io",
        selector: "\\Ahttps?://alice.github.io.*\\z",
        replacement: "github.com/alice")
      create(:origin, :banned, identifier: "alice.github.io", banned_reason: "spam")

      expect(url_errors("https://alice.github.io/post")).to eq(["is from banned origin alice.github.io: spam"])
    end
  end

  it "sets domain_name from url" do
    story = Story.new
    {
      "http://example.com:8000/" => "example.com",
      "http://www3.example.com/goose" => "example.com",
      "http://flub.example.com" => "flub.example.com",
      "https://Example.COM/Path" => "example.com",
      "http://www10.org" => "www10.org",
      "invalid" => nil
    }.each_pair do |url, host|
      story.url = url
      expect(story.domain_name).to eq(host)
    end
  end

  it "has an origin straight out of the db, when Rails doesn't use setters" do
    s = create(:story, url: "https://example.com/foo.html")
    s = Story.find(s.id)
    expect(s.origin.identifier).to eq("example.com")
    s.url = "http://example.org"
    expect(s.origin.identifier).to eq("example.org")
    s.url = "invalid"
    expect(s.origin).to be_nil
  end

  it "converts a title to a url slug properly" do
    s = create(:story, title: "Hello there, this is a title")
    expect(s.title_as_slug).to eq("hello_there_this_is_title")

    s = create(:story, title: "Hello _ underscore")
    expect(s.title_as_slug).to eq("hello_underscore")

    s = create(:story, title: "Hello, underscore")
    expect(s.title_as_slug).to eq("hello_underscore")

    s = build(:story, title: "The One-second War (What Time Will You Die?) ")
    expect(s.title_as_slug).to eq("one_second_war_what_time_will_you_die")
  end

  it "is not editable by another non-admin user" do
    s = create(:story)
    expect(s.is_editable_by_user?(s.user)).to be true

    u = create(:user)
    expect(s.is_editable_by_user?(u)).to be false
  end

  context "fetching titles" do
    let(:story_directory) { Rails.root.join "spec/fixtures/story_pages/" }

    # this is more elaborate than the previous system, because now it needs to know the content type
    def fake_response(content, type, code = "200")
      res = Net::HTTPResponse.new(1.0, code, "OK")
      res.add_field("content-type", type)
      # we can't seemingly just set body, so...
      allow(res).to receive(:body).and_return(content)
      res
    end

    it "can fetch PDF titles properly" do
      content = File.read(story_directory + "titled.pdf")
      res = fake_response(content, "application/pdf")
      s = build(:story)
      s.fetched_response = res
      expect(s.fetched_attributes[:title]).to eq("Taking a Long Look at QUIC")
    end

    it "can fetch its title properly" do
      content = File.read(story_directory + "title_ampersand.html")
      res = fake_response(content, "text/html")
      s = build(:story)
      s.fetched_response = res
      expect(s.fetched_attributes[:title]).to eq("B2G demo & quick hack // by Paul Rouget")

      content = File.read(story_directory + "title_google.html")
      res = fake_response(content, "text/html")
      s = build(:story)
      s.fetched_response = res
      expect(s.fetched_attributes[:title]).to eq("Google")
    end

    it "does not follow rel=canonical when this is to the main page" do
      url = "https://www.mcsweeneys.net/articles/who-said-it-donald-trump-or-regina-george"
      s = build(:story, url: url)
      s.fetched_response = File.read(story_directory + "canonical_root.html")
      expect(s.fetched_attributes[:url]).to eq(url)
    end

    it "does not assign canonical url when the response is non-200" do
      url = "https://www.mcsweeneys.net/a/who-said-it-donald-trump-or-regina-george"
      content = File.read(story_directory + "canonical_error.html")
      res = fake_response(content, "text/html", "404")

      expect_any_instance_of(Sponge)
        .to receive(:fetch)
        .and_return(Net::HTTPResponse.new(1.0, 404, "OK"))

      s = build(:story, url: url)
      s.fetched_response = res
      expect(s.fetched_attributes[:url]).to eq(url)
    end

    it "assigns canonical when url when it resolves 200" do
      url = "https://www.mcsweeneys.net/a/who-said-it-donald-trump-or-regina-george"
      canonical = "https://www.mcsweeneys.net/articles/who-said-it-donald-trump-or-regina-george"
      content = File.read(story_directory + "canonical_error.html")
      res = fake_response(content, "text/html")

      expect_any_instance_of(Sponge)
        .to receive(:fetch)
        .and_return(Net::HTTPResponse.new(1.0, 200, "OK"))

      s = build(:story, url: url)
      s.fetched_response = res
      expect(s.fetched_attributes[:url]).to eq(canonical)
    end

    context "with unicode" do
      it "can fetch unicode titles properly" do
        # Sponge#fetch returns a binary string
        content = "<!DOCTYPE html><html><title>你好世界！ Here’s a fancy apostrophe</title></html>".b
        res = fake_response(content, "text/html")
        s = build(:story)
        s.fetched_response = res
        expect(s.fetched_attributes[:title]).to eq("你好世界！ Here’s a fancy apostrophe")
      end
    end
  end

  it "sets the url properly" do
    s = build(:story, title: "blah")
    s.url = "https://factorable.net/"
    s.valid?
    expect(s.url).to eq("https://factorable.net/")
  end

  it "strips whitespace and invisible characters from around its url" do
    s = build(:story, url: " https://example.com/a.pdf?dl=0\uFEFF\u00A0\n")

    expect(s.url).to eq("https://example.com/a.pdf?dl=0")
    expect(s).to be_valid
  end

  it "calculates tag changes properly" do
    s = create(:story, title: "blah", tags: Tag.where(tag: ["tag1", "tag2"]))

    s.tags_was = s.tags.to_a
    s.tags = Tag.where(tag: ["tag2"])
    expect(s.tag_changes).to eq("tags" => ["tag1 tag2", "tag2"])
  end

  it "logs tag additions from user suggestions properly" do
    s = create(:story, title: "blah", tags: Tag.where(tag: ["tag1"]), description: "desc")

    u1 = create(:user)
    s.save_suggested_tags_for_user!(["tag1", "tag2"], u1)
    s.reload

    u2 = create(:user)
    s.save_suggested_tags_for_user!(["tag1", "tag2"], u2)

    mod_log = Moderation.last
    expect(mod_log.moderator_user_id).to eq(nil)
    expect(mod_log.story_id).to eq(s.id)
    expect(mod_log.reason).to match(/Automatically changed/)
    expect(mod_log.action).to match(/tags from "tag1" to "tag1 tag2"/)
  end

  it "logs moderations properly" do
    mod = create(:user, :moderator)

    s = create(:story, title: "blah", tags: Tag.where(tag: ["tag1", "tag2"]),
      description: "desc")

    s.title = "changed title"
    s.description = nil
    s.tags_was = s.tags.to_a
    s.tags = Tag.where(tag: ["tag1"])

    s.editor = mod
    s.moderation_reason = "not about tag2"
    s.save!

    mod_log = Moderation.last
    expect(mod_log.moderator_user_id).to eq(mod.id)
    expect(mod_log.story_id).to eq(s.id)
    expect(mod_log.reason).to eq("not about tag2")
    expect(mod_log.action).to match(/title from "blah" to "changed title"/)
    expect(mod_log.action).to match(/tags from "tag1 tag2" to "tag1"/)
  end

  it "doesn't log changes to the derived fields normalized_url and domain" do
    mod = create(:user, :moderator)

    s = create(:story, url: "https://example.com/1")

    s.url = "https://example.org/2"
    s.tags_was = s.tags.to_a
    s.editor = mod
    s.moderation_reason = "fixed link"
    s.save!

    mod_log = Moderation.last
    expect(mod_log.story_id).to eq(s.id)
    expect(mod_log.action).to_not match(/normalize|domain/)
  end

  describe "check_not_new_domain_from_new_user" do
    it "stops a new user submitting a domain's first story, but not an Origin that's part of a domain" do
      create(:domain, :medium)
      create(:story, url: "https://seen.example/post")
      newbie = create(:user, created_at: 1.day.ago)

      seen = build(:story, url: "https://seen.example/other", user: newbie)
      unseen = build(:story, url: "https://unseen.example/post", user: newbie)
      part_of_domain = build(:story, url: "https://medium.com/bob/post", user: newbie)
      from_old_user = build(:story, url: "https://unseen.example/post")

      expect(seen).to be_valid
      expect(unseen).not_to be_valid
      expect(unseen.errors[:url]).to include("is an unseen domain from a new user.")
      expect(part_of_domain).to be_valid
      expect(from_old_user).to be_valid
    end
  end

  describe "url=" do
    it "saves a new Origin with the Story, not when the URL is assigned" do
      create(:domain, :medium)

      story = build(:story, url: "https://medium.com/alice/post")

      expect(story.origin.identifier).to eq("medium.com/alice")
      expect(Origin.find_by(identifier: "medium.com/alice")).to be_nil
      story.save!
      expect(Origin.find_by(identifier: "medium.com/alice").stories_count).to eq(1)
    end

    it "uses the domain's Origin when a Domain gives an invalid identifier" do
      create(:domain, :medium, replacement: "\\1")

      story = create(:story, url: "https://medium.com/alice/post")

      expect(story.reload.origin.identifier).to eq("medium.com")
    end

    it "requires an Origin for a Story with a url" do
      story = build(:story, url: "https://example.com/post")
      story.origin = nil

      expect(story).not_to be_valid
      expect(story.errors).to include(:origin)

      expect(build(:story, url: nil, description: "text")).to be_valid
    end

    it "doesn't save a Story without its Origin when the Origin is invalid" do
      story = build(:story, origin: build(:origin, identifier: "alice"))

      expect(story).not_to be_valid
      expect(story.errors).to include(:origin)
    end
  end

  describe "#public_similar_stories" do
    it "lists the similar headline stories that the user can see" do
      old = {url: "https://example.com", created_at: (Story::RECENT_DAYS + 1).days.ago}
      similar = create(:story, **old)
      create(:story, :merged, **old)
      create(:story, :deleted, **old)
      story = create(:story, url: "https://example.com/")

      expect(story.public_similar_stories(nil)).to eq([similar])
    end
  end

  describe "#similar_stories" do
    it "finds stories with similar URLs" do
      s1 = create(:story, url: "https://example.com", created_at: (Story::RECENT_DAYS + 1).days.ago)
      s2 = create(:story, url: "https://example.com/")
      expect(s1.similar_stories).to eq([s2])
      expect(s2.similar_stories).to eq([s1])
    end

    it "does not include stories merged into one topic" do
      headline = create(:story)
      first = create(:story, :merged, merged_into: headline, url: "https://example.com", created_at: (Story::RECENT_DAYS + 1).days.ago)
      unrelated = create(:story, url: "https://example.com/#unrelated", created_at: (Story::RECENT_DAYS + 1).days.ago)
      repost = create(:story, :merged, merged_into: headline, url: "https://example.com/")

      expect(first.reload.similar_stories).to eq([unrelated])
      expect(repost.reload.similar_stories).to eq([unrelated])
    end

    it "doesn't throw exceptions at brackets" do
      s = create(:story, url: "http://aaonline.fr/search.php?search&criteria[title-contains]=debian")
      expect(s.similar_stories).to eq([])
    end

    it "finds arxiv html page and pdf URLs with the same arxiv identifier" do
      s1 = create(:story,
        url: "https://arxiv.org/abs/2101.07554",
        created_at: (Story::RECENT_DAYS + 1).days.ago)
      s2 = create(:story, url: "https://arxiv.org/pdf/2101.07554")

      expect(s1.similar_stories).to eq([s2])
      expect(s2.similar_stories).to eq([s1])
    end

    it "finds similar arxiv html page and pdf URLs that contain a pdf extension" do
      s1 = create(:story,
        url: "https://arxiv.org/abs/2101.09188",
        created_at: (Story::RECENT_DAYS + 1).days.ago)
      s2 = create(:story, url: "https://arxiv.org/pdf/2101.09188.pdf")

      expect(s1.similar_stories).to eq([s2])
      expect(s2.similar_stories).to eq([s1])
    end

    it "finds similar www.youtube and youtu.be URLs" do
      s1 = create(:story,
        url: "https://www.youtube.com/watch?v=7Pq-S557XQU",
        created_at: (Story::RECENT_DAYS + 1).days.ago)

      s2 = create(:story, url: "https://youtu.be/7Pq-S557XQU")

      expect(s1.similar_stories).to eq([s2])
      expect(s2.similar_stories).to eq([s1])
    end

    it "finds similar www.youtube and m.youtube URLs" do
      s1 = create(:story,
        url: "https://www.youtube.com/watch?v=7Pq-S557XQU",
        created_at: (Story::RECENT_DAYS + 1).days.ago)

      s2 = create(:story, url: "https://m.youtube.com/watch?v=7Pq-S557XQU")

      expect(s1.similar_stories).to eq([s2])
      expect(s2.similar_stories).to eq([s1])
    end

    it "accepts playlists" do
      s = Story.new(url: "https://www.youtube.com/playlist?list=PLZdCLR02grLpIQQkyGLgIyt0eHE56aJqd")
      s.valid?
      expect(s.errors[:url]).to be_empty
    end
  end

  describe "update_score_and_recalculate" do
    let(:story) { create(:story) }

    it "deducts from score when users flag" do
      expect(story.score).to eq(1) # from submitter's upvote
      flagger = create(:user)
      Vote.on(story:, vote: -1, user: flagger, reason: "S")
      expect(story.reload.score).to eq(0)
      expect(story.reload.flags).to eq(1)
    end

    it "doesn't deduct from score if flagging user commented" do
      expect(story.score).to eq(1) # from submitter's upvote
      flagger = create(:user)
      create(:comment, story: story, user: flagger)
      Vote.on(story:, vote: -1, user: flagger, reason: "S")
      expect(story.reload.score).to eq(1)
      expect(story.reload.flags).to eq(0)
    end

    it "doesn't deduct from score if hiding user didn't flag" do
      expect(story.score).to eq(1) # from submitter's upvote
      hider = create(:user)
      HiddenStory.hide_story_for_user(story, hider)
      expect(story.reload.score).to eq(1)
      expect(story.reload.flags).to eq(0)
    end
  end

  describe "#headline and #subhead?" do
    it "is false for an unsaved story" do
      expect(build(:story)).not_to be_subhead
      expect(build(:story)).not_to be_headline
    end

    it "is whether the story is the headline or not" do
      headline = create(:story)
      merged = create(:story, :merged, merged_into: headline)
      headline.reload

      expect(headline).to be_headline
      expect(headline).not_to be_subhead
      expect(merged).to_not be_headline
      expect(merged).to be_subhead
    end

    it "follows a merge and an unmerge of the same object" do
      headline = create(:story)
      story = create(:story)

      headline.topic.merge!(story)
      merged_after_merge = story.subhead?
      story.topic.unmerge!(story)

      expect(merged_after_merge).to be(true)
      expect(story).not_to be_subhead
    end
  end

  describe "#headline" do
    it "is the story a merged story is merged into" do
      headline = create(:story)
      merged = create(:story, :merged, merged_into: headline)

      expect(merged.headline).to eq(headline)
    end

    it "is the story itself when it is not merged" do
      headline = create(:topic, stories_count: 2).headline

      expect(headline.headline).to eq(headline)
    end

    it "is the story itself when unsaved" do
      story = build(:story)

      expect(story.headline).to eq(story)
    end
  end

  describe "#already_posted_recently?" do
    it "returns true when trying to submit a URL that's been submitted w/o an anchor in it" do
      create(:story, url: "https://www.example.com/article.html")
      story_has_url_with_anchor = build(:story, url: "https://www.example.com/article.html#main")

      expect(story_has_url_with_anchor.already_posted_recently?).to be true
    end

    it "returns true when trying to submit a URL that's been submitted with an anchor in it" do
      create(:story, url: "https://www.example.com/article.html#main")
      story_has_url_without_anchor = build(:story, url: "https://www.example.com/article.html")

      expect(story_has_url_without_anchor.already_posted_recently?).to be true
    end
  end

  describe "#is_gone?" do
    context "when the story is deleted" do
      it "returns true" do
        story = build_stubbed(:story, :deleted)

        result = story.is_gone?

        expect(result).to be true
      end
    end

    context "when the story is not deleted" do
      it "returns false if the user isn't banned" do
        user = build_stubbed(:user)
        story = build_stubbed(:story, score: -2, is_deleted: false, user: user)

        expect(story.is_gone?).to be false
      end

      it "returns false if the story has positive score" do
        user = build_stubbed(:user, :banned)
        story = build_stubbed(:story, score: 2, is_deleted: false, user: user)

        expect(story.is_gone?).to be false
      end

      it "returns false if the story is moderated" do
        user = build_stubbed(:user, :banned)
        story = build_stubbed(:story, score: -2, is_deleted: false, is_moderated: true, user: user)

        expect(story.is_gone?).to be false
      end

      it "returns true when the story was removed by heavy flagging of banned user" do
        user = build_stubbed(:user, :banned)
        story = build_stubbed(:story, score: -2, is_deleted: false, user: user)

        expect(story.is_gone?).to be true
      end
    end
  end

  describe "scopes" do
    context "recent" do
      it "returns the newest stories that have not yet reached the front page" do
        front_page = [create(:story, title: "Front Page"), create(:story, title: "Front Page 2")]
        flagged = create(:story, title: "New Story", score: -2, flags: 3)

        expect(Topic.front_page).to match_array(front_page.map(&:topic))
        expect(Story.recent).to eq([flagged])
      end

      it "includes a merged story when its topic is on the front page" do
        merged = create(:story, :merged)

        expect(Story.recent).to eq([merged])
      end
    end

    describe "newest" do
      let(:tag) { create :tag }
      let!(:story1) { create :story, title: "Hello 1", url: "http://example.com/1", tags: [tag] }
      let!(:story2) { create :story, title: "Hello 2", url: "http://example.com/2" }
      let(:user) { create :user }

      context "exclude tags are emtpy" do
        subject(:stories) { Story.newest(user) }

        it "returns two stories" do
          expect(stories.length).to eq(2)
        end

        it "first story in a list is last created" do
          expect(stories.first).to eq(story2)
        end

        it "last story in a list is first created" do
          expect(stories.last).to eq(story1)
        end
      end

      context "exclude tags are provided" do
        subject(:stories) { Story.newest(user, [tag]) }

        it "returns only one story without tag" do
          expect(stories).to eq([story2])
        end
      end
    end

    describe "newest_by_user" do
      let(:user) { create(:user) }
      let(:submitter) { create(:user) }

      def story_titles_from(submitter:, basic: user)
        Story.newest_by_user(basic, submitter).map(&:title)
      end

      context "when submitter is viewing their own stories" do
        it "sees their stories" do
          create(:story, user: submitter, title: "Own story")
          expect(story_titles_from(submitter:)).to include("Own story")
        end

        it "sees their own deleted stories" do
          create(:story, user: submitter, title: "deleted story", is_deleted: 1)
          expect(story_titles_from(basic: submitter, submitter:)).to include("deleted story")
        end
      end

      it "users don't see others' deleted stories" do
        create(:story, user: submitter, title: "deleted story", is_deleted: 1)
        expect(story_titles_from(basic: nil, submitter:)).not_to include("deleted story")
      end
    end
  end

  describe "suggestions" do
    it "replaces a user's suggestion when they suggest again" do
      # ActiveRecord::Base.logger = Logger.new STDOUT

      story = create :story, tags: Tag.where(tag: "tag1")
      user = create(:user)

      # simulate two POSTs to /s/abc123/suggestions
      story.save_suggested_tags_for_user!(["tag2"], user)
      story.save_suggested_tags_for_user!(["tag2"], user)

      story.reload
      expect(story.tags.map(&:tag)).to eq(["tag1"])
    end

    it "does not auto-accept suggestion if quorum is not met" do
      story = create(:story, title: "hello", url: "http://example.com/")
      user = create(:user)

      story.save_suggested_title_for_user!("new title", user)

      expect(story.title).to eq("hello")
    end

    it "auto-accept suggestion once quorum is met" do
      story = create(:story, title: "hello", url: "http://example.com/")
      user1 = create(:user)
      user2 = create(:user)

      story.save_suggested_title_for_user!("new title", user1)
      story.save_suggested_title_for_user!("new title", user2)

      expect(story.title).to eq("new title")
    end

    it "notifies story creator upon auto-accepted suggestion" do
      creator = create(:user)
      story = create(:story, user: creator, title: "hello", url: "http://example.com/")
      user1 = create(:user)
      user2 = create(:user)

      expect(creator.received_messages.length).to eq(0)

      story.save_suggested_title_for_user!("new title", user1)
      story.save_suggested_title_for_user!("new title", user2)

      expect(creator.reload.received_messages.length).to eq(1)
    end
  end

  describe ".hydrate" do
    it "selects the user's vote, hide and save of each story" do
      user = create(:user)
      voted, flagged, hidden, saved = create_list(:story, 4)
      Vote.on(vote: 1, user:, story: voted)
      Vote.on(vote: -1, user:, story: flagged, reason: "O")
      HiddenStory.hide_story_for_user(hidden, user)
      SavedStory.save_story_for_user(saved, user)

      stories = Story.where(id: [voted, flagged, hidden, saved]).order(:id).hydrate(user)

      expect(stories.map(&:current_upvoted?)).to eq([true, false, false, false])
      expect(stories.map(&:current_vote)).to eq([1, -1, nil, nil])
      expect(stories.map(&:current_vote_reason)).to eq(["", "O", nil, nil])
      expect(stories.map(&:is_hidden_by_cur_user)).to eq([false, false, true, false])
      expect(stories.map(&:is_saved_by_cur_user)).to eq([false, false, false, true])
    end

    it "selects nothing for a visitor" do
      story = create(:story)

      expect(Story.hydrate(nil).sole).to have_attributes(id: story.id, current_vote: nil, is_hidden_by_cur_user: false)
    end
  end

  describe ".title_maximum_length" do
    subject { Story::TITLE_MAX_LENGTH }

    it { is_expected.to eq(150) }
  end

  describe "PREVENTING ALL-CAPS TITLES" do
    it "can't be all caps" do
      s = build(:story, title: "MICROSOFT ACQUIRES LINUX")
      s.valid?
      expect(s.errors[:title].first).to include("ASCII")
    end

    it "but calvin is allowed to scream in his traditional WWDC posts" do
      s = build(:story, title: "WWDC 3000")
      s.valid?
      expect(s.errors[:title].first).to include("ASCII")
      s.user = build(:user, username: "calvin")
      assert s.valid?
    end
  end
end
