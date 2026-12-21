require "rails_helper"

describe Sponge do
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
