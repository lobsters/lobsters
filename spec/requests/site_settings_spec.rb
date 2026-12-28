# The settings script/setup-ubuntu --production and script/set-domain write to /etc/lobsters/env

require "rails_helper"

RSpec.describe "site settings from the environment", type: :request do
  def with_env(vars)
    was = vars.keys.index_with { ENV[it] }
    ENV.update(vars)
    yield
  ensure
    ENV.update(was)
  end

  it "defaults to lobste.rs over https" do
    with_env("SITE_DOMAIN" => nil, "SITE_NAME" => nil, "SITE_TLS" => nil, "MAIL_DELIVERY" => nil) do
      expect(Rails.application.root_url).to eq("https://lobste.rs/")
      expect(Rails.application.name).to eq("Lobsters")
      expect(Rails.application.mail_enabled?).to be true
    end
  end

  it "can run at an IP address without TLS" do
    with_env("SITE_DOMAIN" => "203.0.113.5", "SITE_TLS" => "off") do
      expect(Rails.application.root_url).to eq("http://203.0.113.5/")
    end
  end

  it "uses https for a domain unless TLS is off" do
    with_env("SITE_DOMAIN" => "example.com", "SITE_TLS" => "on") do
      expect(Rails.application.root_url).to eq("https://example.com/")
    end
  end

  describe "the about page" do
    it "is about Lobsters on Lobsters" do
      get "/about"
      expect(response.body).to include("computing-focused community")
    end

    it "is generic on any other site" do
      with_env("SITE_NAME" => "Test Site") do
        get "/about"
        expect(response).to be_successful
        expect(response.body).to include("Test Site is a community")
        expect(response.body).to_not include("computing-focused community")
      end
    end
  end

  describe "inviting someone when the site can't send email" do
    let(:user) { create(:user, created_at: 1.year.ago, karma: 100) }

    before { sign_in user }

    it "shows the inviter the link" do
      with_env("MAIL_DELIVERY" => "off") do
        post "/invitations", params: {email: "bob@example.com"}
      end
      expect(flash[:success]).to include("/invitations/#{user.invitations.last.code}")
    end

    it "doesn't show the link when it was emailed" do
      post "/invitations", params: {email: "bob@example.com"}
      expect(flash[:success]).to eq("Successfully e-mailed invitation to bob@example.com")
    end
  end

  describe "db/seeds.rb in production" do
    let(:seeds) { Rails.root.join("db/seeds.rb").to_s }

    # the suite's database is already seeded, so get those records out of the way
    before do
      User.update_all("username = 'old-' || username, email = 'old-' || email")
      Category.update_all("category = 'old-' || category")
      Tag.update_all("tag = 'old-' || tag")
      allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new("production"))
    end

    it "creates the admin from the environment instead of test/test" do
      with_env("ADMIN_USERNAME" => "alice", "ADMIN_EMAIL" => "alice@example.com", "ADMIN_PASSWORD" => "hunter2hunter2") do
        load seeds
      end
      admin = User.find_by!(username: "alice")
      expect(admin).to be_is_admin
      expect(admin.authenticate("hunter2hunter2")).to be_truthy
      expect(User.where(username: "test")).to be_empty
    end

    it "refuses to run without them" do
      with_env("ADMIN_USERNAME" => nil, "ADMIN_EMAIL" => nil, "ADMIN_PASSWORD" => nil) do
        expect { load seeds }.to raise_error(KeyError)
      end
      expect(User.where(username: %w[System test])).to be_empty
    end

    it "leaves nothing behind if the admin isn't valid" do
      with_env("ADMIN_USERNAME" => "root", "ADMIN_EMAIL" => "alice@example.com", "ADMIN_PASSWORD" => "hunter2hunter2") do
        expect { load seeds }.to raise_error(ActiveRecord::RecordInvalid)
      end
      expect(User.where(username: "System")).to be_empty
    end
  end
end
