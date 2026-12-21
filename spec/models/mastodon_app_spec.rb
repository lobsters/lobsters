require "rails_helper"

RSpec.describe MastodonApp, type: :model do
  describe "#sanitized_instance_name" do
    it "accepts an instance name" do
      expect(MastodonApp.sanitized_instance_name("example.com")).to eq("example.com")
    end

    it "accepts urls" do
      expect(MastodonApp.sanitized_instance_name("https://example.com")).to eq("example.com")
      expect(MastodonApp.sanitized_instance_name("https://example.com/")).to eq("example.com")
      expect(MastodonApp.sanitized_instance_name("https://example.com/@user")).to eq("example.com")
    end

    it "accepts a user id" do
      expect(MastodonApp.sanitized_instance_name("user@example.com")).to eq("example.com")
      expect(MastodonApp.sanitized_instance_name("@user@example.com")).to eq("example.com")
    end

    it "drops query strings and fragments" do
      expect(MastodonApp.sanitized_instance_name("https://example.com?x=1")).to eq("example.com")
      expect(MastodonApp.sanitized_instance_name("example.com#x")).to eq("example.com")
    end

    it "rejects things that aren't hostnames" do
      expect(MastodonApp.sanitized_instance_name("")).to be_nil
      expect(MastodonApp.sanitized_instance_name("localhost")).to be_nil
      expect(MastodonApp.sanitized_instance_name("example.com:8080")).to be_nil
      expect(MastodonApp.sanitized_instance_name("javascript:alert(1)")).to be_nil
      expect(MastodonApp.sanitized_instance_name("ex ample.com")).to be_nil
    end
  end
end
