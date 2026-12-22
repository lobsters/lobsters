xml.item do
  xml.title story.title
  xml.link Routes.url_or_comments_url(story)
  xml.guid Routes.story_short_id_url(story)
  xml.author "#{story.domain&.domain_name} #{story.user_is_author? ? "by" : "via"} #{story.user.username}"
  xml.pubDate story.created_at.rfc822
  xml.comments Routes.title_url(story)
  description = story.markeddown_description.to_s
  if story.url.present?
    description += content_tag(:p, link_to("Comments", Routes.title_url(story)))
  end
  xml.description description
  story.taggings.each do |tagging|
    xml.category tagging.tag.tag
  end
end
