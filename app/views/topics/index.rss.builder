xml.instruct! :xml, version: "1.0"
xml.rss version: "2.0", "xmlns:atom": "http://www.w3.org/2005/Atom" do
  xml.channel do
    xml.title Rails.application.name + (@title.present? ? ": #{@title}" : "")
    xml.link Rails.application.root_url
    xml.tag! "atom:link", nil, href: request.original_url, rel: :self
    xml.description @title
    xml.pubDate @topics.first.headline.created_at.rfc822 if @topics.any?
    xml.ttl 120

    @topics.each do |topic|
      xml << render(partial: "stories/item", formats: [:rss], locals: {story: topic.headline})
    end
  end
end
