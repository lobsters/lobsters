require "rails_helper"

RSpec.describe SendWebmentionJob, type: :job do
  it "sends unescaped urls for Sponge to encode" do
    expect_any_instance_of(Sponge).to receive(:try_fetch)
      .with("https://e.example/wm", :post, {"source" => "https://a.example/1", "target" => "https://b.example/2"}, nil, {}, 3)
    SendWebmentionJob.new.send_webmention("https://a.example/1", "https://b.example/2", "https://e.example/wm")
  end

  it "doesn't double-escape urls" do
    escape = ->(url) { URI::RFC2396_PARSER.escape(url, SendWebmentionJob::UNSAFE_IN_URL) }
    expect(escape["https://example.com/a%20b#c"]).to eq("https://example.com/a%20b#c")
    expect(escape["https://example.com/[a]"]).to eq("https://example.com/%5Ba%5D")
  end
end
