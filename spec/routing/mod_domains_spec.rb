require "rails_helper"

describe "domains routing", type: :routing do
  it "#create" do
    expect(post("/mod/domains")).to route_to(
      controller: "mod/domains",
      action: "create",
      format: "html"
    )
  end

  it "#edit" do
    expect(get("/mod/domains/github.com/edit")).to route_to(
      controller: "mod/domains",
      action: "edit",
      domain_name: "github.com",
      format: "html"
    )
  end

  it "#update" do
    expect(patch("/mod/domains/github.com")).to route_to(
      controller: "mod/domains",
      action: "update",
      domain_name: "github.com",
      format: "html"
    )
  end
end
