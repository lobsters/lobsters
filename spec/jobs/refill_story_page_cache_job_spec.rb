require "rails_helper"

RSpec.describe RefillStoryPageCacheJob, type: :job do
  include ActiveJob::TestHelper

  describe "#perform" do
    let!(:story1) { create(:story) }
    let!(:story2) { create(:story) }

    it "queues a job to rerender the page of each topic" do
      create(:story, :merged, merged_into: story1)
      create(:story, :deleted)

      RefillStoryPageCacheJob.perform_now

      assert_enqueued_jobs(2, queue: :refill_story_pages)
      [story1, story2].each { expect(CachePageJob).to have_been_enqueued.with(Routes.title_path(it)) }
    end
  end
end
