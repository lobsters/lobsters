require "rails_helper"

describe Utils do
  describe "URL_RE" do
    {
      "https://example.com" => true, # basic
      "https://e.com" => true, # short domain for smaller examples
      "https://e.com/" => true,
      "https://e.com:4000" => true,
      "https://e.com:4000/" => true,
      "https://example" => false,
      "https://example/" => false,
      "https://e.com." => false,
      "https://e.com./" => false,
      "https://e.com./index.html" => false,
      "https://e.com.:4000/" => false,
      "https://e.com/index.html" => true,
      "https://en.wikipedia.org/wiki/Clerks_(film)" => true, # parens ok
      "http://aaonline.fr/search.php?search&criteria[title-contains]=debian" => true, # brackets ok
      "https://e.com/?foo=bar#anchor" => true, # querystring, anchor
      "https://groups.google.com/forum/#!searchin/alt.hackers/Linus|sort:relevance" => false,
      "https://e.com/caf\u00e9" => false, # not ASCII
      "https://e.com/post (2011)" => false,
      "https://e.com/ " => false,
      "https://e e.com/" => false,
      "https://user:pass@e.com/" => false,
      "https://e.com?a=b.c/d" => true, # querystring without a path
      "https://e.com#a.b/c" => true,
      "https://evil.com%5C@e.com/" => false
    }.each do |input, valid|
      it "validates" do
        ret = Utils::URL_RE.match? input
        expect(ret).to eq(valid), "URL_RE.match? #{input} expected #{valid} but got #{ret}"
      end
    end
  end

  describe ".domain_name_of" do
    it "extracts domains from URLs, normalizing away www" do
      {
        "http://example.com:8000/" => "example.com",
        "https://www.Cool.Startup.com/press-release" => "cool.startup.com",
        "http://www3.example.com/goose" => "example.com",
        "http://www10.org/cdrom/papers/275/" => "www10.org"
      }.each { |url, domain_name| expect(Utils.domain_name_of(url)).to eq(domain_name) }
    end

    it "is nil without a valid domain" do
      [
        "",
        " ",
        nil,
        "invalid",
        "http://localhost/x",
        "ftp://example.com/",
        "example.com/post",
        "https://example.com/ "
      ].each do |url|
        expect(Utils.domain_name_of(url)).to be_nil
      end
    end
  end

  describe ".silence_streams" do
    it "is defined" do
      expect(Utils.methods).to include(:silence_stream)
    end
  end
end
