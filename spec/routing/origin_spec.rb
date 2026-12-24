require "rails_helper"

describe "origin routing" do
  it "routes a single origin" do
    assert_recognizes({controller: "stories", action: "for_origin", identifier: "github.com/alice", format: nil}, "/origins/github.com/alice")
  end
end
