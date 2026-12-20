require "rails_helper"

RSpec.describe Origin, type: :model do
  let(:mod) { create(:user, :moderator) }

  it "bans and unbans are modlogged" do
    origin = create(:origin, identifier: "github.com/alice")

    origin.ban_by_user_for_reason!(mod, "spam")

    expect(origin.reload).to be_banned
    expect([origin.banned_by_user, origin.banned_reason]).to eq([mod, "spam"])
    expect(origin.moderations.pluck(:action, :reason, :moderator_user_id)).to eq([["Banned", "spam", mod.id]])

    origin.unban_by_user_for_reason!(mod, "mercy")

    expect(origin.reload).not_to be_banned
    expect([origin.banned_at, origin.banned_by_user, origin.banned_reason]).to eq([nil, nil, nil])
    expect(origin.moderations.order(:id).pluck(:action, :reason)).to eq([["Banned", "spam"], ["Unbanned", "mercy"]])
  end
end
