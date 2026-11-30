class BannedIpsController < ApplicationController
  caches_page :index, if: -> { params[:ip].blank? }

  def index
    dir = Rails.env.production? ? "/etc/iptables" : "fixtures/iptables"
    @groups = {}
    @groups = (File.read(File.join(dir, "rules.v4")) +
              File.read(File.join(dir, "rules.v6")))
      .split("\n")
      .select { it.starts_with?("-A PREROUTING") && it.ends_with?("-j DROP") }
      .map { it.delete_prefix("-A PREROUTING -s ").delete_suffix(" -j DROP") }
      .map { it.split(" -m comment --comment ") }
      .group_by { |_, comment| comment_text(comment) }
      .transform_values { |drops| drops.map(&:first).uniq.sort_by { sort_ips(it) } }

    @ip = params[:ip].to_s.strip
    return if @ip.blank?

    begin
      addr = IPAddr.new(@ip)
    rescue IPAddr::Error
      flash.now[:error] = "#{@ip} is not a valid IP address"
      return
    end
    @groups = @groups
      .transform_values { |ranges| ranges.select { IPAddr.new(it).include?(addr) } }
      .reject { |_, ranges| ranges.empty? }
  rescue Errno::ENOENT
    flash[:error] = "IP ban files not found"
  rescue Errno::EACCES
    flash[:error] = "App server is missing permission to read IP ban files"
  end

  private

  def comment_text(comment)
    return "No comment recorded" if comment.nil?
    comment.delete_prefix('"').delete_suffix('"').gsub(/\\(["\\'])/, '\1')
  end

  def sort_ips(cidr)
    ip = IPAddr.new(cidr)
    [ip.ipv4? ? 4 : 6, ip.to_i]
  end
end
