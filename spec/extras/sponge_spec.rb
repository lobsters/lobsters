require "rails_helper"

describe Sponge do
  describe "#fetch" do
    before { allow(Resolv).to receive(:getaddresses).and_return(["1.2.3.4"]) }

    it "refuses ports that aren't the default for http and https" do
      expect(Net::HTTP).to_not receive(:new)

      %w[
        http://example.com:22/
        http://example.com:443/
        https://example.com:80/
        https://user@example.com:8443/
        http://1.2.3.4:6379/
        //example.com:22/
        ftp://example.com/
      ].each do |url|
        expect { Sponge.new.fetch(url) }.to raise_error(BadPortError), url
      end
    end

    it "refuses a redirect to another port" do
      redirect = Net::HTTPFound.new("1.1", "302", "Found")
      redirect["location"] = "http://example.com:22/"
      expect_any_instance_of(Net::HTTP).to receive(:request).once.and_return(redirect)

      expect { Sponge.new.fetch("https://example.com/") }.to raise_error(BadPortError)
    end
  end

  describe "#try_fetch" do
    it "ignores other people's problems" do
      expect(Sponge.new.try_fetch("http://localhost/status")).to be_nil
    end

    it "returns nil for a bad certificate" do
      allow(Resolv).to receive(:getaddresses).and_return(["1.2.3.4"])
      allow_any_instance_of(Net::HTTP).to receive(:request)
        .and_raise(OpenSSL::SSL::SSLError, "certificate verify failed")

      expect(Sponge.new.try_fetch("https://expired.example.com/")).to be_nil
    end

    it "raises errors that are internal to Sponge" do
      s = Sponge.new
      allow(s).to receive(:fetch).and_raise(NoMethodError)
      expect { s.try_fetch("https://example.com/") }.to raise_error(NoMethodError)
    end
  end
end
