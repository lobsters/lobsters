class HomeController < ApplicationController
  caches_page :for_domain, :for_origin, :newest, :newest_by_user, :recent

  # for rss feeds, load the user's tag filters if a token is passed
  before_action :find_user_from_rss_token, only: [:newest, :upvoted]
  before_action { @page = page }
  before_action :require_logged_in_user, only: [:upvoted]

  def newest
    @stories, @show_more = get_from_cache(newest: true) {
      paginate Story.newest(@user, filtered_tags.map(&:id))
    }

    @title = "Newest Stories"
    @above = {partial: "stories/subnav"}

    @rss_link = {
      title: "RSS 2.0 - Newest Items",
      href: user_token_link(newest_url(format: :rss))
    }

    @last_read_timestamp = if params[:last_read_timestamp]
      Time.zone.at(params[:last_read_timestamp].to_i)
    else
      @user&.last_read_newest_story
    end

    @user&.touch(:last_read_newest_story)

    last_read_marker_shown = @stories.any? { |story| @last_read_timestamp&.after?(story.created_at) }
    unless last_read_marker_shown
      @next_page_params = {last_read_timestamp: @last_read_timestamp.to_i}
    end

    respond_to do |format|
      format.html { render action: "index" }
      format.rss {
        if @user && params[:token].present?
          @title += " - Private feed for #{@user.username}"
        end

        render action: "stories", layout: false
      }
      format.json { render json: @stories }
    end
  end

  def newest_by_user
    by_user = User.find_by!(username: params[:user])

    @stories, @show_more = paginate Story.newest_by_user(@user, by_user)

    @title = "Newest Stories by #{by_user.username}"
    @above = {partial: "newest_by_user", locals: {newest_by_user: by_user}}

    respond_to do |format|
      format.html { render action: "index" }
      format.rss {
        render action: "stories", layout: false
      }
      format.json { render json: @stories }
    end
  end

  def recent
    @stories, @show_more = get_from_cache(recent: true) {
      paginate Story.recent(@user, filtered_tags.map(&:id))
    }

    @title = "Recent Stories"
    @above = {partial: "stories/subnav"}
    @below = {partial: "recent"}

    # our list is unstable because upvoted stories get removed, so point at /newest.rss
    @rss_link = {title: "RSS 2.0 - Newest Items", href: user_token_link(newest_url(format: :rss))}

    render action: "index"
  end

  def for_domain
    @domain = Domain.find_by!(domain: params[:domain_name])

    @stories, @show_more = get_from_cache(domain: @domain.domain) do
      paginate @domain.stories.base(@user).order(id: :desc)
    end

    @title = @domain.domain
    @above = {partial: "for_domain", locals: {domain: @domain, stories: @stories}}

    @rss_link = {
      title: "RSS 2.0 - For #{@domain.domain}",
      href: domain_url(@domain, format: :rss)
    }

    respond_to do |format|
      format.html { render action: "index" }
      format.rss { render action: "stories", layout: false }
      format.json { render json: @stories }
    end
  end

  def for_origin
    @origin = Origin.find_by!(identifier: params[:identifier])

    @stories, @show_more = get_from_cache(identifier: @origin.identifier) do
      paginate @origin.stories.base(@user).order(id: :desc)
    end

    @title = @origin.identifier
    @above = {partial: "for_origin", locals: {origin: @origin, stories: @stories}}

    @rss_link = {
      title: "RSS 2.0 - For #{@origin.identifier}",
      href: origin_url(@origin, format: :rss)
    }

    respond_to do |format|
      format.html { render action: "index" }
      format.rss { render action: "stories", layout: false }
      format.json { render json: @stories }
    end
  end

  def upvoted
    @stories, @show_more = get_from_cache(upvoted: true, user: @user) {
      paginate @user.upvoted_stories.visible_to(@user).includes(:tags).order("votes.id DESC")
    }

    @title = "Upvoted Stories"
    @above = "saved/subnav"

    @rss_link = {
      title: "RSS 2.0 - Upvoted Stories",
      href: user_token_link(upvoted_stories_path(format: :rss))
    }

    respond_to do |format|
      format.html { render action: :index }
      format.rss {
        if @user && params[:token].present?
          @title += " - Private feed for #{@user.username}"
        end

        render action: "stories", layout: false
      }
      format.json { render json: @stories }
    end
  end

  private

  def page
    p = params[:page].to_i
    if p == 0
      p = 1
    elsif p < 0 || p > (2**32)
      raise ActionController::RoutingError.new("page out of bounds")
    end
    p
  end

  def paginate(scope)
    stories = scope.limit(Story::PER_PAGE + 1).offset((page - 1) * Story::PER_PAGE).for_presentation.hydrate(@user).to_a
    [stories.first(Story::PER_PAGE), stories.size > Story::PER_PAGE]
  end

  def get_from_cache(opts = {}, &)
    # don't cache if there's a user because they can have hidden stories; visitors can filter tags by cookie
    if Rails.env.development? || @user || filtered_tags.any?
      yield
    else
      key = opts.merge(page: page).sort.map { |k, v| "#{k}=#{v.to_param}" }.join(" ")
      begin
        Rails.cache.fetch("stories #{key}", expires_in: 45, &)
      rescue Errno::ENOENT => e
        # Rails.logger.error "error fetching stories #{key}: #{e}"
        yield
      end
    end
  end
end
