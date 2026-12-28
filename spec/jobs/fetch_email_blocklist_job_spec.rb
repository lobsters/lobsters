require "rails_helper"

RSpec.describe FetchEmailBlocklistJob, type: :job do
  def stub_response(body)
    allow_any_instance_of(Sponge).to receive(:fetch).and_return(instance_double(Net::HTTPOK, body: body.to_json))
  end

  it "stores the decoded blocklist" do
    stub_response(type: "file", encoding: "base64", content: Base64.encode64("spam.example\n"))
    expect(File).to receive(:write).with(FetchEmailBlocklistJob::STORAGE_PATH, "spam.example\n")
    FetchEmailBlocklistJob.new.perform
  end

  it "doesn't overwrite the blocklist on an unexpected response" do
    stub_response(type: "file", encoding: "none", content: "")
    expect(File).to_not receive(:write)
    expect { FetchEmailBlocklistJob.new.perform }.to raise_error(/Unexpected email blocklist/)
  end
end
