require "rails_helper"

describe "merged stories", type: :request do
  let(:user) { create(:user) }
  let(:mod) { create(:user, :moderator) }
  let(:story) { create(:story, title: "A comonad is like tapas") }
  let!(:merged_story) { create(:story, :merged, title: "Hot take", merged_into: story) }

  def page
    Nokogiri::HTML(response.body)
  end

  def titles
    page.css("ol.stories h2").map(&:text).map(&:strip)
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

    it "removes the user's upvote when unvoting merged story" do
      Vote.on(story: merged_story, vote: 1, user: user)

      post "/stories/#{merged_story.short_id}/unvote"

      expect(response).to be_successful
      expect(merged_story.reload.score).to eq(1)
    end

    it "records a flag when flagging merged story" do
      post "/stories/#{merged_story.short_id}/flag", params: {reason: "S"}

      expect(response).to be_successful
      expect(merged_story.reload.flags).to eq(1)
    end
  end

  describe "loading a merged story" do
    it "redirects a merged story to its header on the target's page" do
      get Routes.title_path(merged_story)

      expect(response).to redirect_to(Routes.title_path(story, anchor: merged_story.header_anchor))
      follow_redirect!
      expect(response.body).to include("&quot;Hot take&quot; has been merged into this story.")
    end

    it "shows both stories and their comments on the target's page" do
      create(:comment, story: story, comment: "tasty analogy")
      create(:comment, story: merged_story, comment: "bold claim")

      get Routes.title_path(story)

      expect(response).to be_successful
      expect(titles).to include("A comonad is like tapas", "Hot take")
      expect(response.body).to include(story.url, merged_story.url)
      expect(response.body).to match(/tasty analogy.*bold claim/m)
    end

    it "offers a comment form for each story" do
      get Routes.title_path(story)

      expect(page.css("textarea[name=comment]").size).to eq(2)
    end

    it "hides a deleted merged story from visitors" do
      create(:comment, story: merged_story, comment: "bold claim")
      merged_story.update!(is_deleted: true, editor: merged_story.user)

      get Routes.title_path(story)

      expect(response).to be_successful
      expect(response.body).to include("A comonad is like tapas")
      expect(response.body).not_to include("Hot take")
      expect(response.body).not_to include("bold claim")
    end

    it "shows the reader's upvote on a comment from the merged story" do
      comment = create(:comment, story: merged_story, comment: "Cool story.")
      sign_in user

      post "/comments/#{comment.short_id}/upvote"
      get Routes.title_path(story)

      expect(comment.reload.score).to eq(2)
      expect(response.body).to include("Cool story.")
      expect(page.css(".comment.upvoted")).to be_present
    end

    it "shows how many users hid each story" do
      alice = create(:user)
      bob = create(:user)
      HiddenStory.hide_story_for_user(story, alice)
      HiddenStory.hide_story_for_user(story, user)
      HiddenStory.hide_story_for_user(merged_story, alice)
      HiddenStory.hide_story_for_user(merged_story, bob)
      sign_in user

      get Routes.title_path(story)

      expect(page.text.squish).to include("hidden by you and 1 other user", "hidden by 2 users")
    end

    it "leaves the stories out of each other's stories with similar links" do
      old = create(:story, url: "https://example.com", created_at: (Story::RECENT_DAYS + 1).days.ago)
      create(:story, url: "https://example.com/", merged_story_id: old.id)

      get Routes.title_path(old)

      expect(response.body).not_to include("Stories with similar links")
    end

    it "counts the merged story's comments in the target's count and in its own" do
      create(:comment, story: story)
      create_list(:comment, 2, story: merged_story)

      get Routes.title_path(story)

      expect(response.body).to include("3 comments", "2 comments", "2 merged")
    end

    it "redirects a comment on a merged story to its anchor on the target's page" do
      comment = create(:comment, story: merged_story)

      get "/c/#{comment.short_id}"

      expect(response).to redirect_to(Routes.title_path(story, anchor: "c_#{comment.short_id}"))
    end

    it "redirects a merged story's json to the target's json" do
      get "/stories/#{merged_story.short_id}", headers: {"Content-Type" => "application/json", "Accept" => "application/json"}

      expect(response).to redirect_to(action: :show, id: story.short_id, format: :json)
    end

    it "includes merged comments in json" do
      on_target = create(:comment, story: story)
      on_merged = create(:comment, story: merged_story)

      get "/s/#{story.short_id}.json"

      json = JSON.parse(response.body)
      expect(json["short_id"]).to eq(story.short_id)
      expect(json["comment_count"]).to eq(2)
      expect(json["comments"].pluck("short_id")).to match_array([on_target.short_id, on_merged.short_id])
    end
  end

  describe "posting comments" do
    it "bumps on /active" do
      newer = create(:story, title: "New hotness", last_comment_at: 1.minute.ago)
      get "/active"
      expect(titles).to eq(["New hotness", story.title])

      sign_in user
      post "/comments", params: {story_id: merged_story.short_id, comment: "fashionably late"}
      get "/active"

      expect(titles).to eq([story.title, "New hotness"])
    end

    it "comment on the merged stories show on the target's page" do
      sign_in user

      post "/comments", params: {story_id: merged_story.short_id, comment: "hot dog"}

      get Routes.title_path(story)
      expect(response.body).to include("hot dog")
    end
  end

  it "shows merged stories on some pages" do
    get "/newest"
    expect(titles).to match_array(["A comonad is like tapas", "Hot take"])
    get "/recent"
    expect(titles).to eq(["Hot take"])
    get "/~#{merged_story.user.username}/stories"
    expect(titles).to eq(["Hot take"])
    expect(page.css(".merge").map(&:text)).to eq(["merged"])

    # but mostly we see only the merge target
    get "/"
    expect(titles).to eq(["A comonad is like tapas"])
    get "/rss"
    expect(response.body).to include("A comonad is like tapas")
    expect(response.body).not_to include("Hot take")
    get "/active"
    expect(titles).to eq(["A comonad is like tapas"])
    get "/t/#{merged_story.tags.first.tag}"
    expect(titles).to eq(["A comonad is like tapas"])
    get "/domains/#{merged_story.domain.domain}"
    expect(titles).to eq(["A comonad is like tapas"])

    # search finds the merge target
    StoryText.sync!(story)
    StoryText.sync!(merged_story)
    get "/search", params: {q: "comonad", what: "stories", order: "newest"}
    expect(response.body).to include("A comonad is like tapas")
    # but not merged stories, probably a bug
    get "/search", params: {q: "take", what: "stories", order: "newest"}
    expect(response.body).to include("0 results")
    expect(response.body).not_to include("Hot take")

    # saved/hidden merged stories vanish, which is definitely a bug
    sign_in user
    kept = create(:story, title: "Still here")
    [kept, merged_story].each { SavedStory.save_story_for_user(it.id, user.id) }
    get "/saved"
    expect(titles).to eq(["Still here"])
    [kept, merged_story].each { HiddenStory.hide_story_for_user(it, user) }
    get "/hidden"
    expect(titles).to eq(["Still here"])
  end

  it "lists a submitter's own merged stories, but not others' stories merged into theirs" do
    create(:story, user: story.user, title: "Second helping", merged_into_story: story)

    get "/~#{story.user.username}/stories"

    expect(titles).to eq(["Second helping", "A comonad is like tapas"])
  end

  it "says which story a merged story was merged into when its URL is submitted again" do
    sign_in user

    post "/stories/check_url_dupe.html", params: {story: {url: merged_story.url}}

    expect(response).to have_http_status(200)
    expect(response.body).to include("Previous discussions for this story")
    expect(response.body).to include(merged_story.title)
    expect(response.body).to include(merged_story.url)
    expect(response.body).to include("merged into")
    expect(response.body).to include(story.title)
    expect(response.body).to include(story.url)
  end

  describe "mod merging stories" do
    before { sign_in mod }

    it "by short_id" do
      other = create(:story, title: "Hot take")

      put "/mod/stories/#{other.short_id}", params: {story: {merge_story_short_id: story.short_id, moderation_reason: "dupe"}}

      expect(response).to be_redirect
      expect(Moderation.last).to have_attributes(story: other, reason: "dupe", action: "merged into #{story.short_id} (A comonad is like tapas)")
      expect(other.reload.merged_into_story).to eq(story)
    end

    it "drops a merged story's notification from the mod inbox" do
      flagged = create(:story, title: "Flag magnet")
      ModNotification.notice!(flagged, "flagged")
      get "/mod/inbox/all"
      expect(titles).to eq(["Flag magnet"])

      put "/mod/stories/#{flagged.short_id}", params: {story: {merge_story_short_id: story.short_id, moderation_reason: "dupe"}}
      get "/mod/inbox/all"

      expect(titles).to be_empty
    end

    it "can unmerge stories" do
      put "/mod/stories/#{merged_story.short_id}", params: {story: {merge_story_short_id: "", moderation_reason: "not a dupe"}}

      expect(Moderation.last).to have_attributes(story: merged_story, reason: "not a dupe")

      get Routes.title_path(story)
      expect(response.body).not_to include("Hot take")

      get Routes.title_path(merged_story)
      expect(response).to be_successful
      expect(response.body).to include("Hot take")
    end

    it "refuses to merge a story into itself" do
      put "/mod/stories/#{story.short_id}", params: {story: {merge_story_short_id: story.short_id, moderation_reason: "oops"}}

      expect(response).to be_successful
      expect(response.body).to include("id cannot be itself")

      get Routes.title_path(story)
      expect(response).to be_successful
    end
  end
end
