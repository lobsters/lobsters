require "rails_helper"

RSpec.describe "BannedIps", type: :request do
  describe "GET /banned-ips" do
    it "loads" do
      get "/banned-ips"
      expect(response.status).to eq(200)
    end

    it "can filter to a single IP" do
      get "/banned-ips"
      cidr = response.body[%r{<li>([\d.]+/\d+)</li>}, 1]
      skip "no IPv4 fixture range" unless cidr
      inside = IPAddr.new(cidr).to_range.first.to_s

      get "/banned-ips", params: {ip: inside}

      expect(response.body).to include("<details open>", "<li>#{cidr}</li>")

      get "/banned-ips", params: {ip: "not an ip"}
      expect(response.body).to include("not a valid IP")
    end
  end
end
