require "rails_helper"

describe "settings", type: :request do
  let(:user) { create(:user, password: "original") }

  before { sign_in user }

  describe "updating password" do
    it "rolls session token" do
      user.password = "original"
      user.save!
      before_token = user.session_token
      post "/settings",
        params: {
          current_password: "original",
          user: {
            password: "replaced",
            password_confirmation: "replaced"
          }
        }
      user.reload
      after_token = user.session_token
      expect(after_token).to_not eq(before_token)
      expect(response.cookies["lobster_trap"]).to_not be_blank

      get "/settings"
      expect(response).to be_successful # still logged in
    end
  end

  describe "updating other settings" do
    it "stays logged in" do
      post "/settings", params: {user: {password: "", about: "hello"}}
      expect(user.reload.about).to eq("hello")

      get "/settings"
      expect(response).to be_successful
    end

    it "requires the current password to change to a password of spaces" do
      post "/settings", params: {user: {password: "   ", password_confirmation: "   "}}
      expect(user.reload.authenticate("original")).to be_truthy
    end

    it "requires the current password to change email" do
      expect {
        post "/settings", params: {user: {password: "", email: "new@example.com"}}
      }.to_not change { user.reload.email }

      post "/settings", params: {current_password: "original", user: {password: "", email: "new@example.com"}}
      expect(user.reload.email).to eq("new@example.com")
    end
  end

  describe "POST /settings/update_avatar_source" do
    it "updates the avatar source" do
      post "/settings/update_avatar_source", params: {user: {avatar_source: User::AVATAR_SOURCES[:GitHub]}}
      expect(user.reload.avatar_source).to eq(User::AVATAR_SOURCES[:GitHub])
    end

    it "refuses to change anything else" do
      post "/settings/update_avatar_source",
        params: {user: {avatar_source: 1, password: "replaced", password_confirmation: "replaced"}}
      expect(response).to have_http_status(:bad_request)
      expect(user.reload.authenticate("original")).to be_truthy
    end
  end

  describe "GET /settings/2fa" do
    it "returns successfully" do
      get "/settings/2fa"
      expect(response).to be_successful
    end
  end

  describe "GET /settings/2fa_enroll" do
    before do
      post "/settings/2fa_auth",
        params: {user: {password: user.password}}
    end

    it "returns successfully" do
      get "/settings/2fa_enroll"
      expect(response).to be_successful
      expect(session[:totp_secret]).not_to be_nil
      expect(session[:totp_secret]).to have_attributes(length: 32)
    end
  end
end
