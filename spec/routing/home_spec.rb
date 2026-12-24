require "rails_helper"

describe "home routing" do
  it "routes a domain" do
    assert_recognizes(
      {controller: "stories", action: "for_domain_name", domain_name: "example.com", format: nil},
      "/domains/example.com"
    )
  end

  it "routes a domain rss feed" do
    assert_recognizes(
      {controller: "stories", action: "for_domain_name", domain_name: "example.com", format: "rss"},
      "/domains/example.com.rss"
    )
  end

  it "doesn't exhibit the rails misdesign from #746 and #1114" do
    # routes supported formats
    expect(get("/recent")).to route_to("stories#recent", format: "html")
    expect(get("/recent.html")).to route_to("stories#recent", format: "html")
    expect(get("/newest.rss")).to route_to("stories#newest", format: "rss")
    expect(get("/newest.json")).to route_to("stories#newest", format: "json")

    # doesn't route unannounced formats
    expect(get("/recent.rss")).not_to be_routable
    expect(get("/top.json")).not_to be_routable

    # definitely doesn't route nonsense formats
    expect(get("/newest.asdf")).not_to be_routable
  end

  it "routes categories" do
    expect(get("/categories/new")).to route_to("categories#new", format: "html")
    expect(get("/categories/foo,bar-baz")).to route_to("topics#category", category: "foo,bar-baz", format: nil)
    expect(get("/categories/a%00b")).not_to be_routable
    expect(get("/categories/a%7Bb/edit")).not_to be_routable
  end

  describe "top" do
    it "routes /top" do
      expect(get("/top")).to route_to("topics#top", format: nil)
    end

    it "routes /top.rss" do
      expect(get("/top.rss")).to route_to("topics#top", format: "rss")
    end

    it "routes /top/1w" do
      expect(get("/top/1w")).to route_to("topics#top", length: "1w", format: nil)
    end

    it "routes /top/1w.rss" do
      expect(get("/top/1w.rss")).to route_to("topics#top", length: "1w", format: "rss")
    end

    it "routes /top/1w/page/2" do
      expect(get("/top/1w/page/2")).to route_to("topics#top", length: "1w", page: "2", format: "html")
    end

    it "doesn't route junk lengths" do
      expect(get("/top/1x")).not_to be_routable
      expect(get("/top/w")).not_to be_routable
      expect(get("/top/1w%00")).not_to be_routable
    end

    it "generates the correct path for paginated top stories" do
      expect(url_for(controller: "topics", action: "top", length: "1w", page: 2, only_path: true)).to eq("/top/1w/page/2")
    end
  end

  describe "rss redirects", type: :request do
    it "/top/rss to /top.rss" do
      expect(get("/top/rss")).to redirect_to("/top.rss")
    end

    it "redirects /top/:length/rss to /top/:length.rss" do
      expect(get("/top/1w/rss")).to redirect_to("/top/1w.rss")
    end

    it "/comments/rss to /comments.rss" do
      expect(get("/comments/rss")).to redirect_to("/comments.rss")
    end
  end
end
