require "rails_helper"

RSpec.describe Domain, type: :model do
  describe "origin" do
    it "takes a selector and replacement to generate an origin identifier" do
      d = Domain.create! domain_name: "github.com",
        selector: "\\Ahttps://(github.com/[^/]+).*\\z",
        replacement: "\\1"
      expect(d.find_or_create_origin("https://github.com/foo").identifier).to eq("github.com/foo")
      expect(d.find_or_create_origin("https://github.com/foo/bar").identifier).to eq("github.com/foo")

      expect(d.find_or_create_origin("https://github.com/FOO").identifier).to eq("github.com/foo")

      expect(d.find_or_create_origin("https://github.com/BAZ").identifier).to eq("github.com/baz")
    end

    it "creates a bare-domain origin for bare and trailing slash URLs" do
      d = Domain.create! domain_name: "github.com",
        selector: "\\Ahttps://(github.com/[^/]+).*\\z",
        replacement: "\\1"
      expect(d.find_or_create_origin("https://github.com/").identifier).to eq("github.com")
      expect(d.find_or_create_origin("https://github.com").identifier).to eq("github.com")
    end

    it "inserts start-and-end-of-line anchors to " do
      d = Domain.new domain_name: "github.com",
        selector: "https://github.com" # not a working selector
      expect(d.selector).to eq("\\Ahttps://github.com\\z")
    end

    it "has a timeout on selector_regexp" do
      d = Domain.new domain_name: "github.com",
        selector: "https://github.com"
      expect(d.selector_regexp.timeout).to be(0.1)
    end

    it "is invalid for invalid regexp" do
      d = Domain.new domain_name: "github.com",
        selector: "\\Ahttps://(github.com/[^/]+.*\\z", # missing ) on capture
        replacement: "\\1"
      expect(d.valid?).to be(false)
      expect(d.errors[:selector].first).to include("invalid Regexp")
    end

    it "updates Origins on existing Stories if selector changes" do
      story = create(:story, url: "https://example.com/foo/bar")
      domain = story.domain
      domain.selector = "\\Ahttps://(example.com/[^/]+).*\\z"
      domain.replacement = "\\1"
      domain.save!

      # origin created
      origin = domain.origins.last
      expect(origin.identifier).to eq("example.com/foo")

      # story updated with origin
      expect(story.reload.origin).to eq(origin)
    end

    it "can share an Origin between Domains" do
      github = create(:domain, :github_with_selector)
      pages = create(:domain, domain_name: "foo.github.io",
        selector: "\\Ahttps?://foo.github.io.*\\z",
        replacement: "github.com/foo")

      from_github = github.find_or_create_origin("https://github.com/foo/bar")
      from_pages = pages.find_or_create_origin("https://foo.github.io/bar")

      expect(from_pages).to be_persisted
      expect(from_pages).to eq(from_github)
    end

    it "attaches a Story to an Origin that another Domain made" do
      github = create(:domain, :github_with_selector)
      github.find_or_create_origin("https://github.com/foo")
      pages = create(:domain, domain_name: "foo.github.io",
        selector: "\\Ahttps?://foo.github.io.*\\z",
        replacement: "github.com/foo")

      story = create(:story, url: "https://foo.github.io/bar")

      expect(story.reload.origin).to eq(Origin / "github.com/foo")
      expect(pages.reload.stories_count).to eq(1)
    end
  end

  describe "origins" do
    it "lists the Origins of its stories and those named under its host" do
      github = create(:domain, :github_with_selector)
      pages = create(:domain, domain_name: "foo.github.io",
        selector: "\\Ahttps?://foo.github.io.*\\z",
        replacement: "github.com/foo")
      story = create(:story, url: "https://foo.github.io/bar")
      banned_unseen = create(:origin, :banned, identifier: "github.com/slopper")
      create(:origin, identifier: "github.com.example/other")

      expect(pages.origins).to contain_exactly(story.origin)
      expect(github.origins).to contain_exactly(story.origin, banned_unseen)
    end
  end

  describe "refresh_origins!" do
    let!(:domain) {
      create(:domain, domain_name: "medium.com",
        selector: "\\Ahttps?://medium.com/+([^/]+).*\\z",
        replacement: "medium.com/\\1")
    }
    let(:fixed_selector) { "\\Ahttps?://medium.com/@?+([^/]+).*\\z" }

    it "moves the Stories onto one Origin and keeps the Origin it emptied" do
      at = create(:story, url: "https://medium.com/@author/aaa", created_at: 3.years.ago)
      bare = create(:story, url: "https://medium.com/author/bbb", created_at: 1.year.ago)
      emptied = at.origin

      domain.update! selector: fixed_selector

      origin = Origin.find_by identifier: "medium.com/author"
      expect([at.reload.origin, bare.reload.origin]).to eq([origin, origin])
      expect(origin.stories_count).to eq(2)
      expect(origin.created_at).to eq(at.created_at)
      expect(emptied.reload.stories_count).to eq(0)
      expect(domain.reload.stories_count).to eq(2)
    end

    it "leaves a ban and its modlog on the Origin it emptied" do
      create(:story, url: "https://medium.com/@author/aaa")
      create(:story, url: "https://medium.com/author/bbb")
      emptied = Origin / "medium.com/@author"
      emptied.ban_by_user_for_reason!(create(:user), "spam")

      domain.update! selector: fixed_selector

      expect(emptied.reload).to be_banned
      expect(Moderation.where(origin: emptied).pluck(:action, :reason)).to eq([["Banned", "spam"]])
      expect(Origin / "medium.com/author").not_to be_banned
    end

    it "does not widen the ban of an author to the host when the rule is removed" do
      alice = create(:story, url: "https://medium.com/alice/aaa").origin
      alice.ban_by_user_for_reason!(create(:user), "spam")

      domain.update! selector: "", replacement: ""

      expect(alice.reload).to be_banned
      expect(alice.stories_count).to eq(0)
      expect(Origin / "medium.com").not_to be_banned
      expect((Origin / "medium.com").stories_count).to eq(1)
    end

    it "does not lose a ban when a rule is added" do
      story = create(:story, url: "https://example.com/alice/post")
      host = story.origin
      host.ban_by_user_for_reason!(create(:user), "spam")

      story.domain.update! selector: "\\Ahttps?://example.com/+([^/]+).*\\z", replacement: "example.com/\\1"

      expect(story.reload.origin.identifier).to eq("example.com/alice")
      expect(story.origin).not_to be_banned
      expect(host.reload).to be_banned
      expect(story.origin.ban).to eq(host)
    end
  end
end
