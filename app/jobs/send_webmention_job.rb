class SendWebmentionJob < ApplicationJob
  queue_as :default

  # like URI::RFC2396_PARSER's default, but leaves alone % (it's already escaped) and # (fragments)
  UNSAFE_IN_URL = %r{[^-_.!~*'()a-zA-Z\d;/?:@&=+$,%#]}

  def endpoint_from_body(html)
    doc = Nokogiri::HTML(html)

    if !doc.css('[rel~="webmention"]').css("[href]").empty?
      doc.css('[rel~="webmention"]').css("[href]").attribute("href").value
    elsif !doc.css('[rel="http://webmention.org/"]').css("[href]").empty?
      doc.css('[rel="http://webmention.org/"]').css("[href]").attribute("href").value
    elsif !doc.css('[rel="http://webmention.org"]').css("[href]").empty?
      doc.css('[rel="http://webmention.org"]').css("[href]").attribute("href").value
    end
  end

  def endpoint_from_headers(header)
    return unless header

    if (matches = header.match(/<([^>]+)>; rel="[^"]*\s?webmention\s?[^"]*"/))
      matches[1]
    elsif (matches = header.match(/<([^>]+)>; rel=webmention/))
      matches[1]
    elsif (matches = header.match(/rel="[^"]*\s?webmention\s?[^"]*"; <([^>]+)>/))
      matches[1]
    elsif (matches = header.match(/rel=webmention; <([^>]+)>/))
      matches[1]
    elsif (matches = header.match(/<([^>]+)>; rel="http:\/\/webmention\.org\/?"/))
      matches[1]
    elsif (matches = header.match(/rel="http:\/\/webmention\.org\/?"; <([^>]+)>/))
      matches[1]
    end
  end

  # Some pages could return a relative link as their webmention endpoint.
  # We need to translate this relative link to an absolute one.
  def uri_to_absolute(uri, req_uri)
    abs_uri = URI.parse(uri)
    if abs_uri.host
      # Already absolute.
      uri
    else
      abs_uri.host = req_uri.host
      abs_uri.scheme = req_uri.scheme
      abs_uri.port = req_uri.port
      abs_uri
    end
  end

  def send_webmention(source, target, endpoint)
    sp = Sponge.new
    sp.timeout = 10
    # Sponge form-encodes these
    sp.try_fetch(endpoint.to_s, :post, {
      "source" => source,
      "target" => target
    }, nil, {}, 3)
  end

  def perform(story)
    # Could have been deleted between creation and now
    return if story.is_gone?
    # Need a URL to send the webmention to
    return if story.url.blank?
    # Don't try to send webmentions in dev
    return if Rails.env.development?

    sp = Sponge.new
    sp.timeout = 10
    response = sp.try_fetch(URI::RFC2396_PARSER.escape(story.url, UNSAFE_IN_URL), :get, {}, nil, {
      "User-agent" => "#{Rails.application.domain} webmention endpoint lookup"
    }, 3)
    return unless response

    wm_endpoint_raw = endpoint_from_headers(response["link"]) ||
      endpoint_from_body(response.body.to_s)
    return unless wm_endpoint_raw

    # Ignore if the URL is invalid
    begin
      wm_endpoint = uri_to_absolute(wm_endpoint_raw, URI.parse(story.url))
    rescue URI::InvalidURIError
      return
    end

    send_webmention(Routes.story_short_id_url(story), story.url, wm_endpoint)
  end
end
