require "rails_helper"

describe "home", type: :request do
  describe "page cache path traversal" do
    around do |example|
      was_caching = ActionController::Base.perform_caching
      was_dir = ActionController::Base.page_cache_directory
      Dir.mktmpdir("rspec-") do |dir|
        ActionController::Base.perform_caching = true
        ActionController::Base.page_cache_directory = dir
        @cache_dir = dir
        example.run
      end
    ensure
      ActionController::Base.perform_caching = was_caching
      ActionController::Base.page_cache_directory = was_dir
    end

    # Removing this works in isolation but introduces fun order-depended test failures.
    before { TopicsController.caches_page :index }

    it "caches the frontpage" do
      get "/"

      expect(response).to have_http_status(200)
      expect(File.exist?(File.join(@cache_dir, "index.html"))).to be true
    end

    it "doesn't let path traversal block the frontpage" do
      expect { get "/page/%2E%2E%2Findex%2Ehtml%2Fx" }.to raise_error(ActionController::RoutingError)

      expect(Dir.children(@cache_dir)).to be_empty
    end
  end

  describe "#category" do
    it "lists stories in the category" do
      story = create(:story)
      get "/categories/#{story.tags.first.category.category}"

      expect(response).to be_successful
      expect(response.body).to include(story.title)
    end
  end

  describe "#index" do
    it "links a story to its domain page, or to its origin page when a Domain names an author" do
      create(:domain, :medium)
      create(:story, url: "https://example.com/post")
      create(:story, url: "https://medium.com/alice/post")

      get "/newest"

      expect(response.body).to include('href="/domains/example.com"')
      expect(response.body).to include('href="/origins/medium.com%2Falice"')
    end
  end

  describe "#for_origin" do
    it "lists the origin's stories and links the domain its stories are from" do
      create(:domain, :github_pages)
      story = create(:story, url: "https://foo.github.io/bar")

      get "/origins/github.com/foo"

      expect(response).to be_successful
      expect(response.body).to include(story.title)
      expect(response.body).to include('(part of <a href="/domains/foo.github.io">foo.github.io</a>):')
    end

    it "links the domain an origin is part of" do
      create(:domain, :medium)
      create(:story, url: "https://medium.com/alice/post")

      get "/origins/medium.com/alice"

      expect(response.body).to include('(part of <a href="/domains/medium.com">medium.com</a>):')
      expect(response.body).to include("1 story from", "1 submitter")
    end

    it "serves the feed of an origin with a path" do
      create(:domain, :medium)
      story = create(:story, url: "https://medium.com/alice/post")

      get "/origins/medium.com/alice.rss"

      expect(response).to be_successful
      expect(response.media_type).to eq("application/rss+xml")
      expect(response.body).to include(story.title)
    end

    it "returns 404 for an unseen origin" do
      expect { get "/origins/unseen.domain/alice" }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it "redirects a domain-only origin to its domain page, keeping the format and page" do
      expect(get("/origins/example.com")).to redirect_to("/domains/example.com")
      expect(get("/origins/example.com.rss")).to redirect_to("/domains/example.com.rss")
      expect(get("/origins/example.com/page/2.json")).to redirect_to("/domains/example.com/page/2.json")
    end

  end

  describe "#for_domain_name" do
    it "lists the stories of a domain-only origin" do
      story = create(:story, url: "https://example.com/post")

      get "/domains/example.com"

      expect(response).to be_successful
      expect(response.body).to include(story.title, "example.com:", "1 story from", "1 submitter", 'href="http://www.example.com/domains/example.com.rss"')
      expect(response.body).not_to include("part of")
    end

    it "lists a domain's stories when a Domain puts them on another domain's origin" do
      create(:domain, :github_pages)
      story = create(:story, url: "https://foo.github.io/bar")
      other = create(:story, url: "https://notfoo.github.io/bar")

      get "/domains/foo.github.io"

      expect(response).to be_successful
      expect(response.body).to include(story.title)
      expect(response.body).to include("foo.github.io:", "1 story from", "1 submitter")
      expect(response.body).not_to include("/domains/foo.github.io/origins")
      expect(response.body).not_to include(other.title)

      get "/domains/foo.github.io.rss"

      expect(response.media_type).to eq("application/rss+xml")
      expect(response.body).to include(story.title)

      get "/domains/foo.github.io.json"

      expect(response.parsed_body.pluck("short_id")).to eq([story.short_id])
    end

    it "lists all the stories from a domain that a Domain splits into origins" do
      create(:domain, :medium)
      alice = create(:story, url: "https://medium.com/alice/post")
      bob = create(:story, url: "https://medium.com/bob/post")

      get "/domains/medium.com"

      expect(response).to be_successful
      expect(response.body).to include(alice.title, bob.title, "medium.com:", "2 stories from", "2 submitters")
      expect(response.body).to include('with <a href="/domains/medium.com/origins">2 origins</a>')
    end

    it "404s for an unseen or malformed domain" do
      expect { get "/domains/unseen.domain" }.to raise_error(ActiveRecord::RecordNotFound)
      expect { get "/domains/foo%20bar" }.to raise_error(ActiveRecord::RecordNotFound)
      expect { get "/domains/foo%20bar.rss" }.to raise_error(ActiveRecord::RecordNotFound)
      expect { get "/domains/foo%20bar/page/2" }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe "origins#for_domain_name" do
    it "lists the origins under a domain" do
      create(:origin, identifier: "github.com/alice")
      create(:origin, :banned, identifier: "github.com/bob")
      create(:origin, identifier: "github.com.example/carol")

      get "/domains/github.com/origins"

      expect(response).to be_successful
      expect(response.body).to include("github.com</a> has 2 origins", "github.com/alice", "github.com/bob", "banned")
      expect(response.body).not_to include("carol")
    end

    it "returns 404 for a domain without origins" do
      expect { get "/domains/unseen.domain/origins" }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe "old singular domain urls" do
    it "redirects to the domain, keeping the format and page" do
      expect(get("/domain/example.com")).to redirect_to("/domains/example.com")
      expect(get("/domain/example.com.rss")).to redirect_to("/domains/example.com.rss")
      expect(get("/domain/example.com/page/2")).to redirect_to("/domains/example.com/page/2")
      expect(get("/domain/foo%20bar")).to redirect_to("/domains/foo%20bar")
    end
  end

  describe "rss" do
    it "renders" do
      link = create(:story)
      text = create(:story, url: nil, description: "text post")

      get "/rss"
      expect(response).to be_successful
      expect(response.body).to include(link.title)
      expect(response.body).to include(text.title)
    end
  end
end
