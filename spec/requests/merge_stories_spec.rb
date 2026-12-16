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

    it "upvotes the merged story" do
      post "/stories/#{merged_story.short_id}/upvote"

      expect(response).to be_successful
      expect(merged_story.reload.score).to eq(2)
    end

    it "hides and unhides the whole topic" do
      post "/stories/#{merged_story.short_id}/hide"

      expect(HiddenStory.where(user: user).pluck(:story_id)).to eq([merged_story.id])
      expect(Topic.hidden_by(user)).to eq([story.topic])

      post "/stories/#{story.short_id}/unhide"

      expect(HiddenStory.where(user: user)).to be_empty
    end

    it "flagging hides the topic, unhiding removes the flag" do
      post "/stories/#{merged_story.short_id}/flag", params: {reason: "S"}

      expect(Topic.hidden_by(user)).to eq([story.topic])

      post "/stories/#{story.short_id}/unhide"

      expect(merged_story.reload).to have_attributes(flags: 0, score: 1)
      expect(HiddenStory.where(user: user)).to be_empty
    end

    it "saves and unsaves the whole topic" do
      post "/stories/#{merged_story.short_id}/save"

      expect(SavedStory.where(user: user).pluck(:story_id)).to eq([merged_story.id])
      expect(Topic.saved_by(user)).to eq([story.topic])

      post "/stories/#{story.short_id}/unsave"

      expect(SavedStory.where(user: user)).to be_empty
    end

    it "offers unhide and unsave for a story hidden or saved before its merge" do
      folded = create(:story)
      HiddenStory.hide_story_for_user(folded, user)
      SavedStory.save_story_for_user(folded, user)
      story.topic.merge!(folded)

      get Routes.title_path(story)

      expect(page.at_css("li.story")[:class].split).to include("hidden", "saved")
      expect(page.css("li.story form.hider").pluck(:action)).to eq([story, merged_story, folded].map { "/stories/#{it.short_id}/unhide" })
      expect(page.css("li.story form.saver").pluck(:action)).to eq([story, merged_story, folded].map { "/stories/#{it.short_id}/unsave" })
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

    it "shows the topic's score" do
      [story, merged_story].each { Vote.on(story: it, vote: 1, user: user) }

      get Routes.title_path(story)

      expect(page.css("ol.stories .voters .upvoter").map(&:text)).to eq(["3"])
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

    it "counts each user who hid any story of the topic once" do
      alice = create(:user)
      bob = create(:user)
      folded = create(:story)
      HiddenStory.hide_story_for_user(story, alice)
      HiddenStory.hide_story_for_user(story, user)
      HiddenStory.hide_story_for_user(folded, alice)
      HiddenStory.hide_story_for_user(folded, bob)
      story.topic.merge!(folded)
      sign_in user

      get Routes.title_path(story)

      expect(page.text.squish.scan(/hidden by [^)]*/)).to eq(["hidden by you and 2 other users"])
    end

    it "leaves the stories out of each other's stories with similar links" do
      old = create(:story, url: "https://example.com", created_at: (Story::RECENT_DAYS + 1).days.ago)
      create(:story, :merged, url: "https://example.com/", merged_into: old)

      get Routes.title_path(old)

      expect(response.body).not_to include("Stories with similar links")
    end

    it "counts total and per-story counts" do
      create(:comment, story: story)
      create_list(:comment, 2, story: merged_story)

      get Routes.title_path(story)

      expect(response.body).to include("1 comment", "2 comments", "total: 3 comments", "2 merged")
    end

    it "redirects a comment on a merged story to its anchor on the target's page" do
      comment = create(:comment, story: merged_story)

      get "/c/#{comment.short_id}"

      expect(response).to redirect_to(Routes.title_path(story, anchor: "c_#{comment.short_id}"))
    end

    it "answers json for each story with only its own comments" do
      on_target = create(:comment, story: story)
      on_merged = create(:comment, story: merged_story)

      get "/s/#{story.short_id}.json"
      target_json = JSON.parse(response.body)
      get "/s/#{merged_story.short_id}.json"
      merged_json = JSON.parse(response.body)

      expect(target_json).to include("short_id" => story.short_id, "url" => story.url, "comment_count" => 1)
      expect(target_json["comments"].pluck("short_id")).to eq([on_target.short_id])
      expect(merged_json).to include("short_id" => merged_story.short_id, "url" => merged_story.url, "comment_count" => 1)
      expect(merged_json["comments"].pluck("short_id")).to eq([on_merged.short_id])
    end
  end

  describe "posting comments" do
    it "bumps on /active" do
      create(:comment, story: story, created_at: 2.minutes.ago)
      create(:comment, story: create(:story, title: "New hotness"), created_at: 1.minute.ago)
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

    it "refills the target's page" do
      sign_in user

      post "/comments", params: {story_id: merged_story.short_id, comment: "hot dog"}

      expect(CachePageJob).to have_been_enqueued.with(Routes.title_path(story))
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
    get "/domains/#{merged_story.domain.domain}"
    expect(titles).to eq(["Hot take", "A comonad is like tapas"])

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

    # search finds the merge target
    StoryText.sync!(story)
    StoryText.sync!(merged_story)
    get "/search", params: {q: "comonad", what: "stories", order: "newest"}
    expect(response.body).to include("A comonad is like tapas")
    # but not merged stories, probably a bug
    get "/search", params: {q: "take", what: "stories", order: "newest"}
    expect(response.body).to include("0 results")
    expect(response.body).not_to include("Hot take")
  end

  it "lists a submitter's own merged stories, but not others' stories merged into theirs" do
    create(:story, :merged, user: story.user, title: "Second helping", merged_into: story)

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

  it "counts comments by story on a story list" do
    create(:comment, story: story)
    create_list(:comment, 2, story: merged_story)

    get "/newest"

    expect(response.body).to include("1 comment", "2 comments")
    expect(response.body).not_to include("3 comments")
  end

  it "lists a merged story on its origin page" do
    response = create(:story, :merged, title: "Response", url: "https://response.example.org/1", merged_into: story)
    response.update_columns(origin_id: create(:origin, domain: response.domain, identifier: "response.example.org/q").id)

    get "/origins/response.example.org/q"

    expect(titles).to eq(["Response"])
  end

  describe "mod merging stories" do
    before { sign_in mod }

    it "by short_id" do
      other = create(:story, title: "Hot take")

      put "/mod/stories/#{other.short_id}", params: {story: {merge_story_short_id: story.short_id, moderation_reason: "dupe"}}

      expect(response).to be_redirect
      expect(Moderation.last).to have_attributes(story: other, reason: "dupe", action: "merged into #{story.short_id} (A comonad is like tapas)")
      expect(other.reload.headline).to eq(story)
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

    it "by url" do
      [
        "/s/#{story.short_id}",
        "/s/#{story.short_id}/some_title",
        "/stories/#{story.short_id}",
        "https://example.com/s/#{story.short_id}/some_title#c_abcdef",
        "https://example.com/s/#{story.short_id}/some_title/comments/abcdef"
      ].each do |url|
        other = create(:story)

        put mod_story_path(other), params: {story: {merge_story_short_id: url, moderation_reason: "dupe"}}

        expect(other.reload.headline).to eq(story)
      end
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

    it "refuses to merge a story into itself, and shows the field again" do
      put "/mod/stories/#{story.short_id}", params: {story: {merge_story_short_id: story.short_id, moderation_reason: "oops"}}

      expect(response).to be_successful
      expect(response.body).to include("id cannot be itself")
      expect(page.at_css("input[name='story[merge_story_short_id]']")["value"]).to eq(story.short_id)

      get Routes.title_path(story)
      expect(response).to be_successful
    end

    it "logs an edit and a merge as one modlog entry" do
      other = create(:story, title: "Hot take")

      put mod_story_path(other), params: {story: {title: "Tepid opinion", merge_story_short_id: story.short_id, moderation_reason: "dupe"}}

      expect(Moderation.where(story: other).pluck(:action)).to eq(
        ["changed title from \"Hot take\" to \"Tepid opinion\", merged into #{story.short_id} (A comonad is like tapas)"]
      )
    end

    it "keeps the merge when the field names no story" do
      put mod_story_path(merged_story), params: {story: {merge_story_short_id: "nosuch", moderation_reason: "typo"}}

      expect(merged_story.reload.headline).to eq(story)
    end

    it "merges a story it deletes" do
      other = create(:story, title: "Hot take")

      patch mod_story_destroy_path(other), params: {story: {merge_story_short_id: story.short_id, moderation_reason: "dupe"}}

      expect(response).to be_redirect
      expect(other.reload).to be_is_deleted
      expect(other.headline).to eq(story)
      expect(Moderation.where(story: other).pluck(:action)).to eq(
        ["deleted story, merged into #{story.short_id} (A comonad is like tapas)"]
      )
    end

    it "unmerges a story it deletes with the field cleared" do
      patch mod_story_destroy_path(merged_story), params: {story: {merge_story_short_id: "", moderation_reason: "spam"}}

      expect(merged_story.reload).to be_is_deleted
      expect(merged_story).not_to be_subhead
      expect_topics_consistent
    end

    it "refills the page of the topic a story joins and removes the pages of the stories it brings" do
      other = create(:story)
      other_merged = create(:story, :merged, merged_into: other)
      was_dir = ActionController::Base.page_cache_directory
      Dir.mktmpdir("rspec-") do |dir|
        ActionController::Base.page_cache_directory = dir
        [other, other_merged].each do |s|
          FileUtils.mkdir_p(File.join(dir, "s", s.short_id))
          File.write(File.join(dir, "s", s.short_id, "#{s.title_as_slug}.html"), "stale")
        end

        put mod_story_path(other), params: {story: {merge_story_short_id: story.short_id, moderation_reason: "dupe"}}

        expect(CachePageJob).to have_been_enqueued.with(Routes.title_path(story))
        expect(Dir.children(File.join(dir, "s"))).to be_empty
      ensure
        ActionController::Base.page_cache_directory = was_dir
      end
    end

    it "refills the pages of an unmerged story and the topic it leaves" do
      put mod_story_path(merged_story), params: {story: {merge_story_short_id: "", moderation_reason: "not a dupe"}}

      expect(CachePageJob).to have_been_enqueued.with(Routes.title_path(story))
      expect(CachePageJob).to have_been_enqueued.with(Routes.title_path(merged_story.reload))
    end

    it "shows the form again when the merge of a story it deletes fails" do
      patch mod_story_destroy_path(story), params: {story: {merge_story_short_id: story.short_id, moderation_reason: "oops"}}

      expect(response).to be_successful
      expect(response.body).to include("id cannot be itself")
      expect(story.reload).not_to be_is_deleted
    end
  end
end
