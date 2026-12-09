require "rails_helper"

describe "tag routing" do
  it "routes a single tag" do
    assert_recognizes({controller: "topics", action: "single_tag", tag: "foo", format: nil}, "/t/foo")
  end

  it "routes a single tag, page 2" do
    assert_recognizes({controller: "topics", action: "single_tag", tag: "foo", page: "2", format: nil}, "/t/foo/page/2")
  end

  it "only routes numeric pages" do
    expect(get("/t/foo/page/100%00%EF%BF%BD")).not_to be_routable
    expect(get("/t/foo/page/2x")).not_to be_routable
    expect(get("/t/foo,bar/page/x")).not_to be_routable
  end

  it "doesn't route junk tags" do
    expect(get("/t/a%00b")).not_to be_routable
    expect(get("/t/a:b")).not_to be_routable
    expect(get("/t/foo,a%7Bb")).not_to be_routable
    expect(get("/t/foo,,bar")).not_to be_routable
    expect(get("/t/a+b")).not_to be_routable
    expect(get("/t/c++,foo")).to route_to("topics#multi_tag", tag: "c++,foo", format: nil)
  end

  it "routes a single tag rss feed" do
    assert_recognizes(
      {controller: "topics", action: "single_tag", tag: "foo", format: "rss"},
      "/t/foo.rss"
    )
  end

  it "routes multiple tags" do
    assert_recognizes(
      {controller: "topics", action: "multi_tag", tag: "foo,bar", format: nil},
      "/t/foo,bar"
    )
  end

  it "routes multiple tags, page 2" do
    assert_recognizes(
      {controller: "topics", action: "multi_tag", tag: "foo,bar", page: "2", format: nil},
      "/t/foo,bar/page/2"
    )
  end

  it "routes multiple tags rss feed" do
    assert_recognizes(
      {controller: "topics", action: "multi_tag", tag: "foo,bar", format: "rss"},
      "/t/foo,bar.rss"
    )
  end

  # ONE tag has gotta be clever
  it "routes the c++ tag" do
    assert_recognizes({controller: "topics", action: "single_tag", tag: "c++", format: nil}, "/t/c++")
    assert_recognizes(
      {controller: "topics", action: "single_tag", tag: "c++", format: "rss"},
      "/t/c++.rss"
    )
  end
end
