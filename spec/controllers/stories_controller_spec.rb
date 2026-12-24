require "rails_helper"

describe StoriesController do
  let(:user) { create(:user) }
  let!(:story) { create(:story, user: user) }
  let(:mod) { create(:user, :moderator) }

  describe "#for_domain_name" do
    it "returns stories for a domain-only origin" do
      get :for_domain_name, params: {domain_name: story.origin.identifier}

      expect(response).to be_successful
      expect(@controller.view_assigns["title"]).to include(story.origin.identifier)
      expect(@controller.view_assigns["stories"]).to include(story)
    end
  end

  describe "#upvoted" do
    it "redirects to the login page" do
      get :upvoted
      expect(response).to be_redirect
    end

    context "when linking to RSS feeds" do
      it "returns a link that routes to the RSS feed" do
        stub_login_as user
        get :upvoted
        expect(get: @controller.view_assigns["rss_link"][:href]).to route_to(
          controller: "stories",
          action: "upvoted",
          format: "rss",
          token: user.rss_token
        )
      end
    end

    context "when accessing RSS feeds" do
      it "supports session-based access" do
        stub_login_as user
        get :upvoted, as: :rss
        expect(response).to be_successful
      end

      it "supports token-based access" do
        get :upvoted, as: :rss, params: {token: user.rss_token}
        expect(response).to be_successful
      end
    end
  end

  describe "#newest_by_user" do
    it "includes stories" do
      by_user = create :user, username: "by_user"

      story = create :story, user: by_user, title: "By user story"

      stub_login_as user
      get :newest_by_user, params: {user: by_user}

      expect(response).to be_successful
      expect(@controller.view_assigns["title"]).to eq("Newest Stories by #{by_user.username}")
      expect(@controller.view_assigns["stories"].map(&:title)).to include(story.title)
    end
  end
end
