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

    def redirect_to(url)
      Net::HTTPFound.new("1.1", "302", "Found").tap { it["location"] = url }
    end

    it "only sends credentials to the original host" do
      requests = []
      responses = [redirect_to("https://b.example/"), Net::HTTPOK.new("1.1", "200", "OK")]
      allow_any_instance_of(Net::HTTP).to receive(:request) do |_http, request|
        requests << request
        responses.shift
      end

      Sponge.new.fetch("https://a.example/", :get, nil, nil, {"Authorization" => "Bearer secret"})
      expect(requests.pluck("Host")).to eq(["a.example", "b.example"])
      expect(requests.pluck("Authorization")).to eq(["Bearer secret", nil])
    end

    it "gives up when the redirect chain passes the timeout" do
      s = Sponge.new
      s.timeout = 3
      allow(s).to receive(:now).and_return(0, 0, 0, 4)
      expect_any_instance_of(Net::HTTP).to receive(:request).once.and_return(redirect_to("https://example.com/2"))

      expect(s.fetch("https://example.com/")).to be_nil
    end

    it "survives a site clearing a cookie it set" do
      s = Sponge.new
      s.set_cookie("example.com", "a", "1")
      s.set_cookie("example.com", "a", "")
      expect(s.cookies("example.com")).to eq("")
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
