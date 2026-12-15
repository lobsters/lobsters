require "rails_helper"

describe "hidden stories", type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  it "hides a story/topic except on their per-user hidden/saved/voted lists" do
    story = create(:story, title: "A comonad is like tapas", url: "https://tapas.example.com/comonad")
    StoryText.sync! story
    Vote.on(vote: 1, user:, story:)
    comment = create(:comment, story:, comment: "Tapas remark")
    Vote.on(vote: 1, user:, comment:)
    HiddenStory.hide_story_for_user(story, user)

    shown = lambda { |path|
      get path
      ["A comonad is like tapas", "Tapas remark"].any? { response.body.include?(it) }
    }

    expect([
      "/",
      "/active",
      "/comments",
      "/domains/tapas.example.com",
      "/newest",
      "/search?q=comonad&what=stories&order=newest",
      "/search?q=remark&what=comments&order=newest",
      "/~#{story.user.username}/stories",
      "/top/1w",
      "/t/#{story.tags.first.tag}"
    ].select { shown.call(it) }).to be_empty
    expect([
      "/hidden",
      "/upvoted/comments",
      "/upvoted/stories"
    ].reject { shown.call(it) }).to be_empty
  end
end
