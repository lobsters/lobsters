# https://www.youtube.com/watch?v=c14M6QeFVgY
class Routes
  class << self
    # this brings in all of config/routes, eg. root_path or story_short_id_url
    include Rails.application.routes.url_helpers

    # class setting

    def default_url_options
      Rails.application.config.action_mailer.default_url_options
    end

    # routes, alphabetically
    def comment_target_path comment, title = false
      options = {anchor: "c_#{comment.short_id}"}
      story = comment.story.headline
      options[:title] = story.title_as_slug if title
      story_short_id_path(story, options)
    end

    def comment_target_url comment, title = false
      options = {anchor: "c_#{comment.short_id}"}
      story = comment.story.headline
      options[:title] = story.title_as_slug if title
      story_short_id_url(story, options)
    end

    def origin_path origin, **options
      identifier = origin.to_param
      identifier.include?("/") ? super(identifier, **options) : domain_path(identifier, **options)
    end

    def origin_url origin, **options
      identifier = origin.to_param
      identifier.include?("/") ? super(identifier, **options) : domain_url(identifier, **options)
    end

    def title_path story, anchor: nil
      story_short_id_path(story, title: story.title_as_slug, anchor:)
    end

    def title_url story, anchor: nil
      story_short_id_url(story, title: story.title_as_slug, anchor:)
    end

    def url_or_comments_path story, *options
      story.url.presence || title_path(story, *options)
    end

    def url_or_comments_url story, *options
      story.url.presence || title_url(story, *options)
    end

    def recognize url_or_path
      Rails.application.routes.recognize_path(URI(url_or_path).path, method: :get)
    rescue ActionController::RoutingError, URI::InvalidURIError
      {}
    end

    def story_image_or_logo_url story, *options
      return Rails.application.root_url + "touch-icon-144.png" if story.url.blank?
      story_image_url(story, *options)
    end
  end
end
