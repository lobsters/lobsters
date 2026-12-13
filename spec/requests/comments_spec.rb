require "rails_helper"

describe "comments", type: :request do
  let(:author) { create(:user) }
  let(:comment) { create(:comment, user: author) }
  let(:user) { create(:user) }

  describe "upvoting" do
    before { sign_in user }

    it "works without js" do
      expect(comment.score).to eq(1)
      expect(comment.reload.score).to eq(1)
      post "/comments/#{comment.short_id}/upvote"
      expect(response).to redirect_to(Routes.comment_target_path(comment, true))
      expect(comment.reload.score).to eq(2)
      expect(Vote.where(user: user).count).to eq(1)
    end

    it "works with js" do
      expect(comment.score).to eq(1)
      expect(comment.reload.score).to eq(1)
      post "/comments/#{comment.short_id}/upvote", xhr: true
      expect(response.status).to eq(200)
      expect(comment.reload.score).to eq(2)
      expect(Vote.where(user: user).count).to eq(1)
    end

    it "does nothing to deleted comments" do
      comment.delete_for_user(comment.user)
      comment.reload
      expect {
        expect(comment.is_deleted).to be true
        post "/comments/#{comment.short_id}/upvote"
        expect(response.status).to eq(400)
      }.to change { comment.reload.score }.by(0)
      expect(Vote.where(user: user).count).to eq(0)
    end
  end

  describe "deleting" do
    before { sign_in author }

    it "works" do
      expect(comment.is_deletable_by_user?(author)).to be true
      post "/comments/#{comment.short_id}/delete"
      comment.reload
      expect(comment.is_deleted).to be true
    end

    it "works even if the comment is flagged" do
      create(:comment, user: author, create_flags: 1)

      expect(comment.is_deletable_by_user?(author)).to be true
      post "/comments/#{comment.short_id}/delete"
      comment.reload
      expect(comment.is_deleted).to be true
    end
  end

  describe "rss" do
    it "renders" do
      comment = create(:comment)

      get "/comments.rss"
      expect(response).to be_successful
      expect(response.body).to include(comment.comment[0..20])
      expect(response.body).to include(comment.user.username)
    end

    it "/~user/comments.rss renders" do
      comment = create(:comment)
      get user_comments_path(comment.user, format: :rss)

      expect(response).to be_successful
      expect(response.body).to include(comment.comment[0..20])
      expect(response.body).to include(comment.user.username)
    end
  end

  describe "previewing" do
    let(:story) { create(:story) }

    before { sign_in user }

    it "doesn't render the collapse checkbox" do
      post "/comments", params: {
        story_id: story.short_id, comment: "preview me", preview: "true"
      }
      expect(response.status).to eq(200)
      expect(response.body).to include("preview")
      expect(response.body).to_not include("comment_folder_button")
    end
  end

  describe "disowning" do
    let(:inactive_user) { create(:user, :inactive) }

    before do
      sign_in author
      comment.update!(created_at: (Comment::DELETEABLE_DAYS + 1).days.ago)
    end

    it "returns 302 for non-xhr request" do
      expect {
        post "/comments/#{comment.short_id}/disown"
        expect(response.status).to eq(302)
      }.to change { comment.reload.user }.from(comment.user).to(inactive_user)
    end

    it "returns 200 for xhr request" do
      expect {
        post "/comments/#{comment.short_id}/disown", xhr: true
        expect(response.status).to eq(200)
      }.to change { comment.reload.user }.from(comment.user).to(inactive_user)
    end
  end

  describe "ancestors without js" do
    let(:story) { create(:story) }
    let(:root) { create(:comment, story: story) }
    let(:mid) { create(:comment, story: story, parent_comment: root) }
    let(:leaf) { create(:comment, story: story, parent_comment: mid, user: author) }

    describe "replying" do
      before { sign_in user }

      it "renders them root-first with the direct parent above the form" do
        get "/comments/#{leaf.short_id}/reply"
        expect(response.status).to eq(200)

        root_at = response.body.index("id=\"c_#{root.short_id}\"")
        mid_at = response.body.index("id=\"c_#{mid.short_id}\"")
        leaf_at = response.body.index("id=\"c_#{leaf.short_id}\"")
        expect(root_at).to be < mid_at
        expect(mid_at).to be < leaf_at

        parent_field = Nokogiri::HTML(response.body).at_css("input[name=parent_comment_short_id]")
        expect(parent_field["value"]).to eq(leaf.short_id)
      end
    end

    describe "editing" do
      before { sign_in author }

      it "renders them root-first" do
        get "/comments/#{leaf.short_id}/edit"
        expect(response.status).to eq(200)

        root_at = response.body.index("id=\"c_#{root.short_id}\"")
        mid_at = response.body.index("id=\"c_#{mid.short_id}\"")
        expect(root_at).to be < mid_at
      end

      it "renders a top-level comment without ancestors" do
        top = create(:comment, story: story, user: author)
        get "/comments/#{top.short_id}/edit"
        expect(response.status).to eq(200)
      end
    end
  end

  describe "json endpoint" do
    let(:story_author) { create(:user) }
    let(:story) { create(:story, user: story_author) }
    let(:comment) { create(:comment, story: story, user: author, comment: "visible comment body") }

    it "returns the comment JSON when the story is visible" do
      get "/c/#{comment.short_id}.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["comment"]).to include("visible comment body")
    end

    it "hides the comment JSON from anonymous users when its story is removed" do
      story.update!(is_deleted: true)

      get "/c/#{comment.short_id}.json"
      expect(response.status).to eq(400)
      expect(response.body).not_to include("visible comment body")
    end

    it "allows the story author to view comment JSON on their removed story" do
      story.update!(is_deleted: true)
      sign_in story_author

      get "/c/#{comment.short_id}.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["comment"]).to include("visible comment body")
    end

    it "allows a moderator to view comment JSON on a removed story" do
      story.update!(is_deleted: true)
      sign_in create(:user, :moderator)

      get "/c/#{comment.short_id}.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["comment"]).to include("visible comment body")
    end

    it "hides the comment JSON from other logged-in users when its story is removed" do
      story.update!(is_deleted: true)
      sign_in user

      get "/c/#{comment.short_id}.json"
      expect(response.status).to eq(400)
      expect(response.body).not_to include("visible comment body")
    end
  end
end
