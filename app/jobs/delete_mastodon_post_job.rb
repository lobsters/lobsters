class DeleteMastodonPostJob < ApplicationJob
  queue_as :default

  def perform(story)
    Mastodon.delete_post(story)
  end
end
