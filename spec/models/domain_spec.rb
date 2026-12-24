require "rails_helper"

RSpec.describe Domain, type: :model do
  describe "origin_identifier" do
    let(:github) {
      Domain.create! domain_name: "github.com",
        selector: "\\Ahttps://(github.com/[^/]+).*\\z",
        replacement: "\\1"
    }

    it "extracts from URLs" do
      expect(github.origin_identifier("https://github.com/foo")).to eq("github.com/foo")
      expect(github.origin_identifier("https://github.com/foo/bar")).to eq("github.com/foo")
      expect(github.origin_identifier("https://github.com/FOO")).to eq("github.com/foo")
    end

    it "is nil if the selector doesn't match" do
      expect(github.origin_identifier("https://github.com/")).to be_nil
      expect(github.origin_identifier("https://github.com")).to be_nil
    end
  end

  describe "selector" do
    it "inserts start-and-end-of-line anchors" do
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
  end

  describe "names_valid_origins" do
    it "validates the resulting origin identifiers" do
      create(:story, url: "https://medium.com/alice/post")
      domain = build(:domain, :medium, replacement: "\\1")

      expect(domain).not_to be_valid
      expect(domain.errors[:replacement].first).to include('turns https://medium.com/alice/post into "alice"')

      domain.replacement = "medium.com/\\1"
      expect(domain).to be_valid
    end
  end

  describe "origins" do
    it "finds the origins with its domain_name" do
      medium = create(:domain, :medium)
      alice = create(:story, url: "https://medium.com/alice/post").origin
      banned_unseen = create(:origin, :banned, identifier: "medium.com/slopper")
      create(:origin, identifier: "medium.com.example/other")

      expect(medium.origins).to contain_exactly(alice, banned_unseen)
      expect(alice.domain).to eq(medium)
    end
  end

  describe "refresh_origins!" do
    let!(:domain) { create(:domain, :medium) }
    let(:fixed_selector) { "\\Ahttps?://medium.com/@?+([^/]+).*\\z" }

    it "moves stories onto one origin" do
      at = create(:story, url: "https://medium.com/@author/aaa", created_at: 3.years.ago)
      bare = create(:story, url: "https://medium.com/author/bbb", created_at: 1.year.ago)
      emptied = at.origin

      domain.update! selector: fixed_selector

      origin = Origin.find_by identifier: "medium.com/author"
      expect([at.reload.origin, bare.reload.origin]).to eq([origin, origin])
      expect(origin.stories_count).to eq(2)
      expect(origin.created_at).to eq(at.created_at)
      expect(emptied.reload.stories_count).to eq(0)
    end

    it "moves subdomains' Stories too" do
      alice = create(:story, url: "https://alice.medium.com/aaa")
      create(:domain, domain_name: "eng.medium.com", selector: "\\Ahttps?://eng\\.medium\\.com.*\\z", replacement: "medium.com/eng")
      eng = create(:story, url: "https://eng.medium.com/bbb")

      domain.update! selector: "\\Ahttps?://(?:medium\\.com/+@?|([^./]+)\\.medium\\.com)([^/]*).*\\z", replacement: "medium.com/\\1\\2"

      expect(alice.reload.origin.identifier).to eq("medium.com/alice")
      expect(alice.origin.stories_count).to eq(1)
      expect((Origin / "alice.medium.com").stories_count).to eq(0)
      expect(eng.reload.origin.identifier).to eq("medium.com/eng")
    end

    it "leaves a ban and modlog on a defunct origins" do
      create(:story, url: "https://medium.com/@author/aaa")
      create(:story, url: "https://medium.com/author/bbb")
      emptied = Origin / "medium.com/@author"
      emptied.ban_by_user_for_reason!(create(:user), "spam")

      domain.update! selector: fixed_selector

      expect(emptied.reload).to be_banned
      expect(Moderation.where(origin: emptied).pluck(:action, :reason)).to eq([["Banned", "spam"]])
      expect(Origin / "medium.com/author").not_to be_banned
    end

    it "does not widen origin bans up to the root domain when removing domains" do
      alice = create(:story, url: "https://medium.com/alice/aaa").origin
      alice.ban_by_user_for_reason!(create(:user), "spam")

      domain.destroy!

      expect(alice.reload).to be_banned
      expect(alice.stories_count).to eq(0)
      expect(Origin / "medium.com").not_to be_banned
      expect((Origin / "medium.com").stories_count).to eq(1)
    end

    it "does not lose a ban when a domain is added" do
      story = create(:story, url: "https://example.com/alice/post")
      whole = story.origin
      whole.ban_by_user_for_reason!(create(:user), "spam")

      create(:domain, domain_name: "example.com", selector: "\\Ahttps?://example.com/+([^/]+).*\\z", replacement: "example.com/\\1")

      expect(story.reload.origin.identifier).to eq("example.com/alice")
      expect(story.origin).not_to be_banned
      expect(whole.reload).to be_banned
      expect(story.origin.ban).to eq(whole)
    end
  end
end
