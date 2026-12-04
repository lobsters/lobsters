require "rails_helper"

describe "short id routing" do
  it "routes alphanumeric short ids" do
    expect(get("/s/abc123/a_title")).to route_to("stories#show", id: "abc123", title: "a_title", format: nil)
    expect(get("/c/abc123")).to route_to("comments#redirect_from_short_id", id: "abc123", format: "html")
    expect(post("/stories/abc123/upvote")).to route_to("stories#upvote", story_id: "abc123", format: "html")
    expect(get("/invitations/abcABC123")).to route_to("signup#invited", invitation_code: "abcABC123", format: "html")
  end

  it "doesn't route junk short ids" do
    expect(get("/s/abc%00")).not_to be_routable
    expect(get("/c/a:b")).not_to be_routable
    expect(post("/stories/a%7Bb/upvote")).not_to be_routable
    expect(get("/messages/a~b")).not_to be_routable
    expect(get("/invitations/a%27b")).not_to be_routable
    expect(get("/hats/a~b/edit")).not_to be_routable
    expect(get("/mod/mails/a%00b")).not_to be_routable
  end
end
