require "rails_helper"

describe "merged stories", type: :request do
  let(:user) { create(:user) }
  let(:mod) { create(:user, :moderator) }
  let(:story) { create(:story) }
  let!(:merged_story) { create(:story, merged_story_id: story.id) }

  def page
    Nokogiri::HTML(response.body)
  end

  context "user votes on merged story" do
    before { sign_in user }

    it "does nothing when upvoting merged story" do
      post "/stories/#{merged_story.short_id}/upvote"

      merged_story.reload
      expect(merged_story.merged_into_story).to eq story
      expect(merged_story.score).to eq(1)
    end

    it "has no effect when hiding merged story" do
      post "/stories/#{merged_story.short_id}/hide"

      merged_story.reload
      expect(merged_story.hider_count).to eq(0)
    end

    it "has no effect when saving merged story" do
      post "/stories/#{merged_story.short_id}/save"

      merged_story.reload
      expect(merged_story.savings.count).to eq(0)
    end
  end

  it "comments on merged stories bump on /active" do
    newer = create(:story, title: "New hotness", last_comment_at: 1.minute.ago)
    get "/active"
    expect(page.css("ol.stories h2").map(&:text).map(&:strip)).to eq(["New hotness", story.title])

    sign_in user
    post "/comments", params: {story_id: merged_story.short_id, comment: "fashionably late"}
    get "/active"

    expect(page.css("ol.stories h2").map(&:text).map(&:strip)).to eq([story.title, "New hotness"])
  end
end
