require "rails_helper"

describe User do
  it "has a valid username" do
    expect { create(:user, username: nil) }.to raise_error
    expect { create(:user, username: "") }.to raise_error
    expect { create(:user, username: "*") }.to raise_error
    # security controls, usernames are used in queries and filenames
    expect { create(:user, username: "a'b") }.to raise_error
    expect { create(:user, username: "a\"b") }.to raise_error
    expect { create(:user, username: "../b") }.to raise_error

    create(:user, username: "newbie")
    expect { create(:user, username: "newbie") }.to raise_error

    create(:user, username: "underscores_and-dashes")
    invalid_username_variants = ["underscores-and_dashes", "underscores_and_dashes", "underscores-and-dashes"]

    invalid_username_variants.each do |invalid_username|
      subject = build(:user, username: invalid_username)
      expect(subject).to_not be_valid
      expect(subject.errors[:username]).to eq(["is already in use (perhaps swapping _ and -)"])
    end

    create(:user, username: "case_insensitive")
    expect { create(:user, username: "CASE_INSENSITIVE") }.to raise_error
    expect { create(:user, username: "case_Insensitive") }.to raise_error
    expect { create(:user, username: "case-insensITive") }.to raise_error
  end

  it "rejects usernames with regexp syntax before checking _ and - collisions" do
    user = build(:user, username: "a_(")

    expect(user).to_not be_valid
    expect(user.errors[:username]).to include("is invalid")
  end

  it "doesn't allow new users to change in < 1 year" do
    user = create(:user, username: "alice", created_at: 6.months.ago)
    user.username = "betty"
    user.valid?
    expect(user.errors[:username].select { |e| e =~ /changed in the last year/ }).to_not be_empty
  end

  it "doesn't allow changing usernames in < 1 year of last change" do
    user = create(:user, username: "alice", created_at: 3.years.ago)
    Username.rename! user: user, from: "alice", to: "betty", by: user, at: 6.months.ago
    user.update_attribute :username, "betty"

    user.username = "eve"
    user.valid?
    expect(user.errors[:username].select { |e| e =~ /changed in the last year/ }).to_not be_empty
  end

  it "allows changing username with no creation/changing in < 1 year" do
    user = create(:user, username: "alice", created_at: 3.years.ago)
    Username.rename! user: user, from: "betty", to: "cool_betty", by: user, at: 2.years.ago
    user.update_attribute :username, "betty"

    user.username = "eve"
    user.valid?
    expect(user.errors[:username].select { |e| e =~ /changed in the last year/ }).to be_empty
  end

  it "doesn't allow changing to a username someone else stopped using in the last 5 years" do
    old = create(:user, username: "alice", created_at: 7.years.ago)
    Username.rename! user: old, from: "alice", to: "bob", by: old, at: 4.years.ago
    old.update_attribute :username, "bob"
    expect(User.find_by(username: "alice")).to be(nil)

    new_user = build(:user, username: "alice")
    new_user.valid?
    expect(new_user.errors[:username].select { |e| e =~ /has been used/ }).to_not be_empty
  end

  it "has a valid email address" do
    create(:user, email: "user@example.com")

    # duplicate
    expect { create(:user, email: "user@example.com") }.to raise_error

    # bad address
    expect { create(:user, email: "user@") }.to raise_error

    # address too long
    expect(build(:user, email: "a" * 95 + "@example.com")).to_not be_valid

    # not a disposable email
    allow(File).to receive(:read).with(FetchEmailBlocklistJob::STORAGE_PATH).and_return("disposable.com")
    expect(build(:user, email: "user@disposable.com")).to_not be_valid
  end

  it "matches the disposable email blocklist literally, not regexp" do
    allow(File).to receive(:read).with(FetchEmailBlocklistJob::STORAGE_PATH).and_return("disposable.com\nother.net\n")

    expect(build(:user, email: "user@other.net")).to_not be_valid
    expect(build(:user, email: "user@d.sposable.com")).to be_valid
    expect(build(:user, email: "user@d.*")).to be_valid
    expect(build(:user, email: "user@(a.com")).to be_valid
  end

  it "has a limit on the password reset token field" do
    user = build(:user, password_reset_token: "a" * 100)
    user.valid?
    expect(user.errors[:password_reset_token]).to eq(["is too long (maximum is 75 characters)"])
  end

  it "has a limit on the session token field" do
    user = build(:user, session_token: "a" * 100)
    user.valid?
    expect(user.errors[:session_token]).to eq(["is too long (maximum is 75 characters)"])
  end

  it "has a limit on the about field" do
    user = build(:user, about: "a" * 16_777_218)
    user.valid?
    expect(user.errors[:about]).to eq(["is too long (maximum is 16777215 characters)"])
  end

  it "has a limit on the rss token field" do
    user = build(:user, rss_token: "a" * 100)
    user.valid?
    expect(user.errors[:rss_token]).to eq(["is too long (maximum is 75 characters)"])
  end

  it "has a limit on the mailing list token field" do
    user = build(:user, mailing_list_token: "a" * 100)
    user.valid?
    expect(user.errors[:mailing_list_token]).to eq(["is too long (maximum is 75 characters)"])
  end

  it "has a limit on the banned reason field" do
    user = build(:user, banned_reason: "a" * 300)
    user.valid?
    expect(user.errors[:banned_reason]).to eq(["is too long (maximum is 255 characters)"])
  end

  it "has a limit on the disabled invite reason field" do
    user = build(:user, disabled_invite_reason: "a" * 300)
    user.valid?
    expect(user.errors[:disabled_invite_reason]).to eq(["is too long (maximum is 200 characters)"])
  end

  it "has a valid homepage" do
    expect(build(:user, homepage: "https://lobste.rs")).to be_valid
    expect(build(:user, homepage: "https://lobste.rs/w00t")).to be_valid
    expect(build(:user, homepage: "https://lobste.rs/w00t.path")).to be_valid
    expect(build(:user, homepage: "https://lobste.rs/w00t")).to be_valid
    expect(build(:user, homepage: "https://ሙዚቃ.et")).to be_valid
    expect(build(:user, homepage: "http://lobste.rs/ሙዚቃ")).to be_valid
    expect(build(:user, homepage: "http://www.lobste.rs/")).to be_valid
    expect(build(:user, homepage: "gemini://www.lobste.rs/")).to be_valid
    expect(build(:user, homepage: "gopher://www.lobste.rs/")).to be_valid

    expect(build(:user, homepage: "http://")).to_not be_valid
    expect(build(:user, homepage: "http://notld")).to_not be_valid
    expect(build(:user, homepage: "http://notld/w00t.path")).to_not be_valid
    expect(build(:user, homepage: "ftp://invalid.protocol")).to_not be_valid
  end

  it "authenticates properly" do
    u = create(:user, password: "hunter2")

    expect(u.password_digest.length).to be > 20

    expect(u.authenticate("hunter2")).to eq(u)
    expect(u.authenticate("hunteR2")).to be false
  end

  it "allows totp codes from the surrounding time steps" do
    u = create(:user)
    u.totp_secret = ROTP::Base32.random

    totp = ROTP::TOTP.new(u.totp_secret)

    travel_to Time.current do
      past_code = totp.at(Time.current - totp.interval)
      expect(u.authenticate_totp(past_code)).to be_truthy

      future_code = totp.at(Time.current + totp.interval)
      expect(u.authenticate_totp(future_code)).to be_truthy
    end
  end

  it "gets an error message after registering banned name" do
    expect { create(:user, username: "admin") }
      .to raise_error("Validation failed: Username is not permitted")
  end

  it "shows a user is banned or not" do
    u = create(:user, :banned)
    user = create(:user)
    expect(u.is_banned?).to be true
    expect(user.is_banned?).to be false
  end

  it "shows a user is active or not" do
    u = create(:user, :banned)
    user = create(:user)
    expect(u.is_active?).to be false
    expect(user.is_active?).to be true
  end

  it "shows a user is recent or not" do
    user = create(:user, created_at: Time.current)
    expect(user.is_new?).to be true
    user = create(:user, created_at: (User::NEW_USER_DAYS + 1).days.ago)
    expect(user.is_new?).to be false
  end

  describe "deactivate!" do
    it "deactivates a user" do
      user = create(:user)

      user.deactivate!

      expect(user.reload.state).to eq("deactivated")
      expect(user.is_active?).to be false
      expect(user.mod_notes).to be_empty
    end

    it "holds a user with negative karma for a moderator to reactivate" do
      create(:user, :inactive)
      user = create(:user, karma: -5)
      email = user.email

      user.deactivate!

      expect(user.reload.state).to eq("held")
      expect(user.is_active?).to be false
      expect(user.email).to eq(email)
      expect(user.mod_notes.last.note).to include("held", "negative karma: -5")
    end

    it "deletes received messages and their notifications" do
      user = create(:user)
      message = create(:message, recipient: user)
      user.notifications.create!(notifiable: message)

      user.deactivate!

      expect(message.reload).to be_deleted_by_recipient
      expect(user.notifications.reload).to be_empty
    end
  end

  it "unbans a user" do
    u = create(:user, :banned)
    expect(u.unban_by_user!(User.first, "seems ok now")).to be true
  end

  it "tells if a user is a heavy self promoter" do
    u = create(:user)

    expect(u.is_heavy_self_promoter?).to be false

    create(:story, title: "ti1", url: "https://a.com/1", user_id: u.id,
      user_is_author: true)
    # require at least 2 stories to be considered heavy self promoter
    expect(u.is_heavy_self_promoter?).to be false

    create(:story, title: "ti2", url: "https://a.com/2", user_id: u.id,
      user_is_author: true)
    # 100% of 2 stories
    expect(u.is_heavy_self_promoter?).to be true

    create(:story, title: "ti3", url: "https://a.com/3", user_id: u.id,
      user_is_author: false)
    # 66.7% of 3 stories
    expect(u.is_heavy_self_promoter?).to be true

    create(:story, title: "ti4", url: "https://a.com/4", user_id: u.id,
      user_is_author: false)
    # 50% of 4 stories
    expect(u.is_heavy_self_promoter?).to be false
  end
end
