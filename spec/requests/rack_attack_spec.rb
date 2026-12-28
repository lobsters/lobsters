require "rails_helper"

describe "Rack::Attack login throttle" do
  # nil means the request isn't counted
  def throttle_key(path, method: "POST")
    env = Rack::MockRequest.env_for("https://example.com/", "REQUEST_METHOD" => method, "REMOTE_ADDR" => "203.0.113.1")
    env["PATH_INFO"] = path
    Rack::Attack.throttles.fetch("login").block.call(Rack::Attack::Request.new(env))
  end

  it "counts login attempts by ip" do
    expect(throttle_key("/login")).to eq("203.0.113.1")
  end

  it "can't be avoided with extra slashes, which Rails ignores" do
    expect(Rails.application.routes.recognize_path("//login", method: :post)).to include(controller: "login")
    expect(throttle_key("//login")).to eq("203.0.113.1")
    expect(throttle_key("///login")).to eq("203.0.113.1")
  end

  it "ignores other requests" do
    expect(throttle_key("/login", method: "GET")).to be_nil
    expect(throttle_key("/stories")).to be_nil
  end
end
