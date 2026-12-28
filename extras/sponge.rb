require "uri"
require "net/https"
require "resolv"
require "ipaddr"

class BadIPsError < StandardError; end

class BadPortError < StandardError; end

class DNSError < StandardError; end

class NoIPsError < StandardError; end

class TooManyRedirects < StandardError; end

class MaxBodyBytesReached < StandardError; end

module Net
  class HTTP
    attr_accessor :address, :custom_conn_address, :skip_close

    def start # :yield: http
      if block_given? && !skip_close
        begin
          do_start
          return yield(self)
        ensure
          do_finish
        end
      end
      do_start
      self
    end

    private

    def conn_address
      if custom_conn_address.to_s != ""
        custom_conn_address
      else
        address
      end
    end
  end
end

class Sponge
  MAX_TIME = 60
  MAX_DNS_TIME = 5

  attr_accessor :debug, :last_res, :timeout, :max_body_bytes

  # primarily sourced from rfc6890
  BAD_NETS = [
    "0.0.0.0/8",
    "10.0.0.0/8",
    "100.64.0.0/10",
    "127.0.0.0/8",
    "169.254.0.0/16",
    "172.16.0.0/12",
    "192.0.0.0/24",
    # "192.0.0.0/29", # mentioned in rfc6890 because of different attributes but is a subset of 192.0.0.0/24
    "192.0.2.0/24",
    # "192.88.99.0/24", # mentioned in rfc6890 but marked Global, 6to4 relay anycast
    "192.168.0.0/16",
    "198.18.0.0/15",
    "198.51.100.0/24",
    "203.0.113.0/24",
    "224.0.0.0/4", # mentioned in rfc5735 only, multicast addresses
    "240.0.0.0/4",
    "255.255.255.255/32",
    "::/128",
    "::1/128",
    "::ffff:0:0/96", # ipv4-mapped
    "64:ff9b::/96", # nat64, can embed private ipv4
    "100::/64",
    "2001::/23",
    "2001:db8::/32",
    "2002::/16", # 6to4, embeds ipv4
    "fc00::/7",
    "fe80::/10",
    "ff00::/8"
  ].freeze

  PORTS = {"http" => 80, "https" => 443}.freeze

  OTHER_PEOPLES_PROBLEMS = [
    # ours
    BadIPsError,
    BadPortError,
    DNSError,
    NoIPsError,
    TooManyRedirects,
    # Ruby/Rails/gems
    EOFError,
    Errno::ECONNREFUSED,
    Errno::ECONNRESET,
    Errno::EHOSTUNREACH,
    Errno::ENETUNREACH,
    Errno::EPIPE,
    Errno::ETIMEDOUT,
    Net::HTTPBadResponse,
    OpenSSL::SSL::SSLError,
    SocketError,
    URI::InvalidURIError,
    Zlib::DataError
  ].freeze

  def initialize
    @cookies = {}
    @timeout = MAX_TIME
    @max_body_bytes = 5.megabytes
  end

  def set_cookie(host, name, val)
    dputs "setting cookie #{name} on domain #{host} to #{val}"

    if !@cookies[host]
      @cookies[host] = {}
    end

    if val.to_s == ""
      @cookies[host].delete(name)
    else
      @cookies[host][name] = val
    end
  end

  def cookies(host)
    cooks = @cookies[host] || {}

    # check for domain cookies
    @cookies.each_key do |dom|
      if dom.length < host.length && dom == host[host.length - dom.length..host.length - 1]
        dputs "adding domain keys from #{dom}"
        cooks = cooks.merge @cookies[dom]
      end
    end

    if cooks
      cooks.map { |k, v| "#{k}=#{v};" }.join(" ")
    else
      ""
    end
  end

  def fetch(url, method = :get, fields = {}, raw_post_data = nil, headers = {}, limit = 10, deadline = now + timeout)
    raise TooManyRedirects.new("http redirection too deep") if limit <= 0

    # timeout covers the whole chain of redirects, not each hop
    if deadline <= now
      dputs "timed out before #{method} #{url}"
      return nil
    end

    uri = URI.parse(url)

    # security: do not connect to arbitrary user-submitted ports
    if uri.port != PORTS[uri.scheme]
      raise BadPortError.new("refusing to talk to #{uri.scheme} port #{uri.port}")
    end

    # we'll manually resolve the ip so we can verify it's not local
    ip = nil
    tip = nil
    ips = []
    retried = false
    begin
      Timeout.timeout(MAX_DNS_TIME) do
        ips = Resolv.getaddresses(uri.host)

        if !ips.any?
          raise NoIPsError
        end

        # pick a random one
        tip = ips[rand(ips.length)]
        ip = IPAddr.new(tip)
      end
    rescue Timeout::Error => e
      if retried
        raise DNSError.new("couldn't resolve #{uri.host} (DNS timeout)")
      else
        retried = true
        retry
      end
    rescue => e
      raise DNSError.new("couldn't resolve #{uri.host} (#{e.inspect})")
    end

    if !ip
      raise DNSError.new("couldn't resolve #{uri.host}")
    end

    if BAD_NETS.select { |n| IPAddr.new(n).include?(ip) }.any?
      # This blocks all requests to localhost, so you might need to comment
      # it out if you're building an end-to-end integration locally.
      raise BadIPsError.new("refusing to talk to IP #{ip}")
    end

    host = Net::HTTP.new(ip.to_s, uri.port)
    host.read_timeout = timeout
    if debug
      host.set_debug_output $stdout
    end

    if uri.scheme == "https"
      host.use_ssl = true
      host.address = uri.host
      host.custom_conn_address = ip.to_s
      host.verify_mode = OpenSSL::SSL::VERIFY_PEER
    end

    send_headers = headers.dup

    path = ((uri.path == "") ? "/" : uri.path)
    if uri.query
      path += "?" + uri.query
    elsif method == :get && raw_post_data
      path += "?" + URI.encode_www_form(raw_post_data)
      send_headers["Content-Type"] = "application/x-www-form-urlencoded"
    end

    if method != :get
      if raw_post_data
        post_data = raw_post_data
        send_headers["Content-Type"] ||= "application/x-www-form-urlencoded"
      else
        post_data = fields.to_query
      end

      send_headers["Content-Length"] = post_data.length.to_s
    end

    path.gsub!(/^\/\//, "/")

    dputs "fetching #{url} (#{ip}) " +
      (uri.user ? "with http auth " + uri.user + "/" + ("*" * uri.password.to_s.length) + " " : "") +
      "by #{method} with cookies #{cookies(uri.host)}"

    send_headers = {
      "Host" => uri.host,
      "Cookie" => cookies(uri.host),
      "Referer" => url.to_s,
      "User-Agent" => "Mozilla/5.0 (compatible) #{Rails.application.domain}",
      "Accept-Encoding" => "identity" # prevent Net:HTTP from accepting zipbombs
    }.merge(send_headers || {})

    if uri.user
      send_headers["Authorization"] = "Basic " +
        ["#{uri.user}:#{uri.password}"].pack("m").delete("\r\n")
    end

    res = nil
    begin
      remaining = deadline - now
      raise Timeout::Error if remaining <= 0 # Timeout.timeout(0) would mean 'no limit'
      Timeout.timeout(remaining) do
        res = case method
        when :get
          host.request(Net::HTTP::Get.new(path, send_headers)) do |r|
            body = "".b
            r.read_body do |chunk|
              body << chunk
              raise MaxBodyBytesReached if body.bytesize > max_body_bytes
            end
            r.body = body
          end
        when :delete
          # The Net::HTTP#delete convenience method doesn't support sending a
          # body, which we need for certain API endpoints (for example, GitHub
          # token revocation).
          req = Net::HTTP::Delete.new(path, send_headers)
          req.body = post_data if post_data
          host.request(req)
        when :patch
          host.patch(path, send_headers)
        when :put
          host.put(path, send_headers)
        when :post
          host.post(path, post_data, send_headers)
        end
      end
    rescue Timeout::Error
      dputs "timed out during #{method}"
      return nil
    rescue MaxBodyBytesReached
      dputs "body larger than #{max_body_bytes} bytes"
      return nil
    end

    res.get_fields("Set-Cookie")&.each do |cook|
      if (p = /^([^=]+)=([^;]*)/.match(cook))
        set_cookie(uri.host, p[1], p[2])
      else
        dputs "unable to match cookie line #{cook}"
      end
    end

    case res
    when Net::HTTPSuccess
      res
    when Net::HTTPRedirection
      # follow
      newuri = URI.parse(res["location"])
      if newuri.host
        dputs "following redirection to " + res["location"]
      else
        # relative path
        newuri.host = uri.host
        newuri.scheme = uri.scheme
        newuri.port = uri.port
        newuri.path = "/#{newuri.path}"

        dputs "following relative redirection to " + newuri.to_s
      end

      # don't leak credentials to wherever we're redirected
      if [newuri.scheme, newuri.host, newuri.port] != [uri.scheme, uri.host, uri.port]
        headers = headers.to_h.reject { |k, _| %w[authorization cookie].include? k.to_s.downcase }
      end

      fetch(newuri.to_s, :get, {}, nil, headers, limit - 1, deadline)
    end
  end

  # Almost all of our use of external URLs is in nice-to-have features where we'd rather
  # drop the activity than try to record, retry, and/or surface an error.
  def try_fetch(url, *args)
    fetch(url, *args)
  rescue *OTHER_PEOPLES_PROBLEMS => e
    # Rails.logger.debug { "Sponge: #{e.class} fetching #{url}: #{e.message}" }
    nil
  end

  def get(url)
    fetch(url, :get)
  end

  def post(url, fields)
    fetch(url, :post, fields)
  end

  private

  def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def dputs(string)
    if debug
      puts string
    end
  end
end
