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
    it "links a story to its domain page, or to its origin page when a rule names an author" do
      create(:domain, domain_name: "medium.com",
        selector: "\\Ahttps?://medium.com/+([^/]+).*\\z",
        replacement: "medium.com/\\1")
      create(:story, url: "https://example.com/post")
      create(:story, url: "https://medium.com/alice/post")

      get "/newest"

      expect(response.body).to include('href="/domains/example.com"')
      expect(response.body).to include('href="/origins/medium.com%2Falice"')
    end
  end

  describe "#for_origin" do
    it "lists the stories of the origin and links the domains they are from" do
      create(:domain, domain_name: "foo.github.io",
        selector: "\\Ahttps?://foo.github.io.*\\z",
        replacement: "github.com/foo")
      story = create(:story, url: "https://foo.github.io/bar")

      get "/origins/github.com/foo"

      expect(response).to be_successful
      expect(response.body).to include(story.title)
      expect(response.body).to include('part of <a href="/domains/foo.github.io">')
    end
  end

  describe "#for_domain" do
    it "returns 404 for non-existent domain" do
      expect { get "/domains/unseen.domain" }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it "serves a whole-host Origin that has no Domain" do
      create(:origin, identifier: "banned.example")

      get "/domains/banned.example"

      expect(response).to be_successful
      expect(response.body).to include("banned.example", "0 stories", "/domains/banned.example.rss")
    end

    it "returns 200 for existing domains" do
      story = create(:story)
      get "/domains/#{story.domain.domain_name}"

      expect(response).to be_successful
      expect(response.body).to include(story.title)
    end

    it "redirects old singular routes" do
      get "/domain/example.com"
      expect(response).to redirect_to("/domains/example.com")

      get "/domain/example.com/page/2"
      expect(response).to redirect_to("/domains/example.com/page/2")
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
