require "rails_helper"

RSpec.describe DeleteMastodonPostJob, type: :job do
  it "deletes the story's post" do
    story = create(:story)
    expect(Mastodon).to receive(:delete_post).with(story)
    DeleteMastodonPostJob.perform_now(story)
  end
end
