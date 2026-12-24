require "rails_helper"

RSpec.describe Origin, type: :model do
  let(:mod) { create(:user, :moderator) }

  it "bans and unbans are modlogged" do
    origin = create(:origin, identifier: "github.com/alice")

    origin.ban_by_user_for_reason!(mod, "spam")

    expect(origin.reload).to be_banned
    expect([origin.banned_by_user, origin.banned_reason]).to eq([mod, "spam"])
    expect(origin.moderations.pluck(:action, :reason, :moderator_user_id)).to eq([["Banned", "spam", mod.id]])

    origin.unban_by_user_for_reason!(mod, "mercy")

    expect(origin.reload).not_to be_banned
    expect([origin.banned_at, origin.banned_by_user, origin.banned_reason]).to eq([nil, nil, nil])
    expect(origin.moderations.order(:id).pluck(:action, :reason)).to eq([["Banned", "spam"], ["Unbanned", "mercy"]])
  end

  it "is named for a domain + path" do
    [
      "example.com",
      "github.com/alice",
      "medium.com/@alice",
      "github.com/search?q=x"
    ].each do |identifier|
      expect(build(:origin, identifier:)).to be_valid
    end

    [
      "org",
      "true",
      "alice",
      "https://example.com",
      "lobsters:alice@example.com",
      "github.com/search?utf8=✓"
    ].each do |identifier|
      expect(build(:origin, identifier:)).not_to be_valid
    end
  end

  describe "domain_name" do
    it "is the identifier's domain" do
      expect(Origin.new(identifier: "github.com/alice").domain_name).to eq("github.com")
      expect(Origin.new(identifier: "Example.com").domain_name).to eq("example.com")
      expect(Origin.find_or_initialize_by(identifier: "medium.com/@alice").domain_name).to eq("medium.com")
      expect(Origin.new(identifier: "alice").domain_name).to be_nil
    end
  end

  describe ".for" do
    it "finds Origin by url" do
      {
        "http://example.com" => "example.com",
        "https://example.com" => "example.com",
        "http://example.com:8000" => "example.com",
        "http://example.com:8000/" => "example.com",
        "http://www3.example.com/goose" => "example.com",
        "https://Blog.Example.com/post" => "blog.example.com",
        "http://www10.org" => "www10.org",
        "http://www10.example.org" => "example.org"
      }.each_pair do |url, identifier|
        expect(Origin.for(url).identifier).to eq(identifier)
      end
      expect(Origin.for("invalid")).to be_nil
    end

    it "finds origins for authors but not roots whether or not a domain exists" do
      create(:domain, :github)

      expect(Origin.for("https://github.com/Foo/bar").identifier).to eq("github.com/foo")
      expect(Origin.for("https://github.com/").identifier).to eq("github.com")
      expect(Origin.for("https://gist.github.com/foo").identifier).to eq("gist.github.com")
    end

    it "falls back to the parent domain's Domain" do
      create(:domain, domain_name: "github.io",
        selector: "\\Ahttps?://([^./]+)\\.github\\.io.*\\z",
        replacement: "github.com/\\1")
      create(:domain, domain_name: "docs.github.io",
        selector: "\\Ahttps?://docs\\.github\\.io/+([^/]+).*\\z",
        replacement: "docs.github.io/\\1")

      expect(Origin.for("https://Alice.github.io/blog/post").identifier).to eq("github.com/alice")
      expect(Origin.for("https://docs.github.io/bob/post").identifier).to eq("docs.github.io/bob")
      expect(Origin.for("https://a.b.github.io/post").identifier).to eq("a.b.github.io")
      expect(Origin.for("https://notgithub.io/post").identifier).to eq("notgithub.io")
    end

    it "finds shared origins from rewrites" do
      create(:domain, :github)
      create(:domain, :github_pages)
      from_pages = create(:story, url: "https://foo.github.io/about").origin

      expect(Origin.for("https://github.com/foo/bar")).to eq(from_pages)
    end
  end

  describe "defunct?" do
    let!(:medium) { create(:domain, :medium) }

    it "is not defunct when banned, which can happen pre-emptively" do
      medium.update! selector: "\\Ahttps?://medium.com/+([^/]+)/.+\\z"
      preemptive = create(:origin, :banned, identifier: "medium.com/carol")
      unbanned = create(:origin, identifier: "medium.com/dave")

      expect(preemptive.current_identifier).to eq("medium.com")
      expect(preemptive).not_to be_defunct
      expect(unbanned).to be_defunct
    end
  end
end
