class TopicsController < ApplicationController
  include IntervalHelper

  caches_page :active, :category, :index, :multi_tag, :single_tag, :top

  # for rss feeds, load the user's tag filters if a token is passed
  before_action :find_user_from_rss_token, only: [:index, :saved]
  before_action { @page = page }
  before_action :require_logged_in_user, only: [:hidden, :saved]
  before_action :show_title_h1, only: [:top]

  def active
    @topics, @show_more = get_from_cache(active: true) {
      paginate Topic.active(@user, filtered_tags.map(&:id))
    }

    @title = "Active Discussions"
    @above = {partial: "active"}

    respond_to do |format|
      format.html { render action: :index }
      format.json { render json: @topics }
    end
  end

  def hidden
    @topics, @show_more = get_from_cache(hidden: true) {
      paginate Topic.hidden(@user, filtered_tags.map(&:id))
    }

    @title = "Hidden Stories"
    @above = {partial: "saved/subnav"}

    render action: "index"
  end

  def index
    @topics, @show_more = get_from_cache(hottest: true) {
      paginate Topic.hottest(@user, filtered_tags.map(&:id))
    }

    @rss_link ||= {
      title: "RSS 2.0",
      href: user_token_link(rss_url)
    }
    @comments_rss_link ||= {
      title: "Comments - RSS 2.0",
      href: user_token_link(comments_url(format: :rss))
    }

    @title = ""
    @root_path = true

    respond_to do |format|
      format.html {
        @meta_tags = [
          {property: "og:type", content: "website"},
          {property: "og:title", content: Rails.application.name},
          {property: "og:image", content: Rails.application.root_url + "touch-icon-144.png"},
          {property: "og:description", content: Rails.application.og_description}
        ]
        render action: "index"
      }
      format.rss {
        if @user
          @title = "Private feed for #{@user.username}"
          render action: "index", layout: false
        else
          content = Rails.cache.fetch("rss", expires_in: (60 * 2)) {
            render_to_string action: "index", layout: false
          }
          render plain: content, layout: false
        end
      }
      format.json { render json: @topics }
    end
  end

  def saved
    @topics, @show_more = get_from_cache(hidden: true) {
      paginate Topic.saved(@user, filtered_tags.map(&:id))
    }

    @rss_link ||= {
      title: "RSS 2.0",
      href: user_token_link(saved_url(format: :rss))
    }

    @title = "Saved Stories"
    @above = {partial: "saved/subnav"}

    respond_to do |format|
      format.html { render action: "index" }
      format.rss {
        if @user
          @title = "Private feed of saved stories for #{@user.username}"
        end
        render action: "index", layout: false
      }
      format.json { render json: @topics }
    end
  end

  def category
    category_params = params[:category].split(",")
    categories = Category.where(category: category_params)

    raise ActiveRecord::RecordNotFound unless categories.length == category_params.length

    @topics, @show_more = get_from_cache(categories: category_params.sort.join(",")) do
      paginate Topic.categories(@user, categories)
    end

    @title = categories.map(&:category).join(" ")
    @above = {partial: "category", locals: {categories: categories}}

    @rss_link = {
      title: "RSS 2.0 - Categorized #{@title}",
      href: category_url(params[:category], format: "rss")
    }

    respond_to do |format|
      format.html { render action: "index" }
      format.rss { render action: "index", layout: false }
      format.json { render json: @topics }
    end
  end

  def single_tag
    @tag = Tag.find_by!(tag: params[:tag])

    @topics, @show_more = get_from_cache(tag: @tag.tag) do
      paginate Topic.tagged(@user, [@tag])
    end

    @related = Rails.cache.fetch("related_#{@tag.tag}", expires_in: 1.day) {
      Tag.related(@tag)
    }
    @title = [@tag.tag, @tag.description].compact.join(" - ")
    @above = {partial: "single_tag", locals: {tag: @tag, related: @related}}
    @below = {partial: "tags/multi_tag_tip"}

    @rss_link = {
      title: "RSS 2.0 - Tagged #{@tag.tag} (#{@tag.description})",
      href: tag_url(@tag, format: :rss)
    }

    respond_to do |format|
      format.html { render action: "index" }
      format.rss { render action: "index", layout: false }
      format.json { render json: @topics }
    end
  end

  def multi_tag
    tag_params = params[:tag].split(",")
    @tags = Tag.where(tag: tag_params)
    raise ActiveRecord::RecordNotFound unless @tags.length == tag_params.length

    @topics, @show_more = get_from_cache(tags: tag_params.sort.join(",")) do
      paginate Topic.tagged(@user, @tags)
    end

    @title = @tags.map do |tag|
      [tag.tag, tag.description].compact.join(" - ")
    end.join(" ")
    @above = {partial: "multi_tag", locals: {tags: @tags}}

    @rss_link = {
      title: "RSS 2.0 - Tagged #{tags_with_description_for_rss(@tags)}",
      href: multi_tag_url(params[:tag], format: :rss)
    }

    respond_to do |format|
      format.html { render action: "index" }
      format.rss { render action: "index", layout: false }
      format.json { render json: @topics }
    end
  end

  def top
    length = time_interval(params[:length])
    if length[:placeholder]
      respond_to do |format|
        format.html { redirect_to top_path(length: "1w") }
        format.rss { redirect_to top_path(length: "1w", format: :rss) }
      end
      return
    end

    @topics, @show_more = get_from_cache(top: true, length: length) {
      paginate Topic.top(@user, length, filtered_tags.map(&:id))
    }

    @title = "Top Stories of the Past #{length[:human]}"
    @above = "stories/subnav"
    @below = "topics/top"

    @rss_link ||= {
      title: "RSS 2.0 - " + @title,
      href: "/top/#{length[:param]}.rss"
    }

    respond_to do |format|
      format.html { render action: "index" }
      format.rss { render action: "index", layout: false }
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
    topics = scope.limit(Story::PER_PAGE + 1).offset((page - 1) * Story::PER_PAGE).for_presentation(@user).hydrate(@user).to_a
    [topics.first(Story::PER_PAGE), topics.size > Story::PER_PAGE]
  end

  def get_from_cache(opts = {}, &)
    # don't cache if there's a user because they can have hidden stories; visitors can filter tags by cookie
    if Rails.env.development? || @user || filtered_tags.any?
      yield
    else
      key = opts.merge(page: page).sort.map { |k, v| "#{k}=#{v.to_param}" }.join(" ")
      begin
        Rails.cache.fetch("topics #{key}", expires_in: 45, &)
      rescue Errno::ENOENT => e
        # Rails.logger.error "error fetching stories #{key}: #{e}"
        yield
      end
    end
  end

  def tags_with_description_for_rss(tags)
    tags.map { |tag| "#{tag.tag} (#{tag.description})" }.join(" ")
  end
end
