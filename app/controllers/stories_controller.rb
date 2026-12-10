class StoriesController < ApplicationController
  include StoryFinder

  content_security_policy(only: :show) do |policy|
    policy.img_src :self, :data, -> { @story&.can_have_images? ? "https:" : "" }
  end

  caches_page :for_domain, :for_origin, :newest, :newest_by_user, :recent, :show

  # for rss feeds, load the user's tag filters if a token is passed
  before_action :find_user_from_rss_token, only: [:newest, :upvoted]
  before_action only: [:for_domain, :for_origin, :newest, :newest_by_user, :recent, :upvoted] do
    @page = page
  end
  before_action :require_logged_in_user_or_400,
    only: [:check_url_dupe, :upvote, :flag, :unvote, :hide, :unhide, :preview, :save, :unsave]
  before_action :require_logged_in_user,
    only: [:destroy, :create, :edit, :fetch_url_attributes, :new, :undelete, :update, :upvoted]
  before_action :verify_user_can_submit_stories, only: [:new, :create]
  before_action :find_user_story, only: [:destroy, :edit, :undelete, :update]
  around_action :track_story_reads, only: [:show], if: -> { @user.present? }
  before_action :show_title_h1, only: [:new, :edit]

  after_action only: [:create, :destroy, :disown, :flag, :undelete, :unvote, :update, :upvote] do
    refill_story_page_cache @story
  end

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

        render action: "index", layout: false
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
        render action: "index", layout: false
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
      format.rss { render action: "index", layout: false }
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
      format.rss { render action: "index", layout: false }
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

        render action: "index", layout: false
      }
      format.json { render json: @stories }
    end
  end

  def create
    return preview if params[:preview]

    @title = "Submit Story"

    @story = Story.new(user: @user)
    update_story_attributes
    update_resubmit_comment_attributes

    if @story.valid? &&
        !@story.already_posted_recently? &&
        (!@story.is_resubmit? || @comment.valid?)

      Story.transaction do
        if @story.save && (!@story.is_resubmit? || @comment.save)
          redirect_to Routes.title_path @story

          if !Rails.env.development?
            SendWebmentionJob.set(wait: 5.minutes).perform_later(@story)
          end

          CreateStoryCardJob.perform_later(@story)
        else
          raise ActiveRecord::Rollback
        end
      end
    elsif @story.new_user_acculturation_error
      flash[:error] = @story.errors.full_messages.join(" ")
      redirect_to mod_mail_path(id: @story.new_user_acculturation_error)
    else
      render action: "new"
    end
  end

  def destroy
    if !@story.is_editable_by_user?(@user) && !@user.is_moderator?
      flash[:error] = "You cannot edit that story."
      return redirect_to "/"
    end

    update_story_attributes
    @story.is_deleted = true
    @story.editor = @user

    if @story.save
      Keystore.increment_value_for("user:#{@story.user.id}:stories_deleted")
      Mastodon.delete_post(@story)
    end

    redirect_to Routes.title_path @story
  end

  def edit
    if !@story.is_editable_by_user?(@user)
      flash[:error] = "You cannot edit that story."
      return redirect_to "/"
    end

    @title = "Edit Story"
  end

  def fetch_url_attributes
    s = Story.new
    s.fetching_ip = request.remote_ip
    s.url = params[:fetch_url]

    render json: s.fetched_attributes
  end

  def new
    @title = "Submit Story"

    @story = Story.new(user_id: @user.id)
    @story.fetching_ip = request.remote_ip

    if params[:url].present?
      @story.url = params[:url]
      sattrs = @story.fetched_attributes

      if sattrs[:url].present? && @story.url != sattrs[:url]
        flash.now[:notice] = "Note: URL has been changed to fetched " \
          "canonicalized version"
        @story.url = sattrs[:url]
      end

      if @story.already_posted_recently?
        # user won't be able to submit this story as new, so just redirect
        # them to the previous story
        flash[:success] = "This URL has already been submitted recently."
        return redirect_to Routes.title_path @story.most_recent_similar
      end

      update_resubmit_comment_attributes

      # ignore what the user brought unless we need it as a fallback
      @story.title = sattrs[:title]
      if @story.title.blank? && params[:title].present?
        @story.title = params[:title]
      end
    end
  end

  def preview
    @story = Story.new
    update_story_attributes
    update_resubmit_comment_attributes
    @story.user_id = @user.id
    @story.previewing = true
    @story.topic = Topic.new(headline: @story, stories_count: 1)

    @story.current_vote = 1
    @story.score = 1

    @story.valid?
    @merged_stories = [@story]

    render action: "new", layout: !request.xhr?
  end

  def show
    # @story was already loaded by track_story_reads for logged-in users
    @story ||= Story.where(short_id: params[:id]).first!
    if @story.subhead?
      respond_to do |format|
        format.html {
          flash[:success] = "\"#{@story.title}\" has been merged into this story."
          return redirect_to Routes.title_path @story.headline, anchor: @story.header_anchor
        }
        format.json {
          return redirect_to(story_path(@story.headline, format: :json))
        }
      end
    end

    if @story.is_gone?
      @moderation = Moderation
        .where(story: @story, comment: nil)
        .where("action LIKE '%deleted story%'")
        .order(id: :desc)
        .first
    end
    if !@story.can_be_seen_by_user?(@user)
      respond_to do |format|
        format.html { return render action: "_missing", status: 404, locals: {story: @story, moderation: @moderation} }
        format.json { raise ActiveRecord::RecordNotFound }
      end
    end

    # canonicalize on title_path for html (json is ok with just short_id)
    if !request.format.json? && params[:title].to_s != @story.title_as_slug
      return redirect_to(Routes.title_path(@story))
    end

    @read_by_notifications = @user ? Comment.where(story_id: @story.topic.stories.ids).where(id: @user.notifications.read.of_comments) : []

    @title = @story.title

    respond_to do |format|
      format.html {
        @meta_tags = [
          {property: "og:type", content: "article"},
          {property: "og:site_name", content: Rails.application.name},
          {property: "og:title", content: @story.title},
          {property: "og:description", content: @story.comments_count.to_s + " " + "comment".pluralize(@story.comments_count)},
          {property: "og:image", content: Routes.story_image_or_logo_url(@story)},
          {property: "article:author", content: Routes.user_url(@story.user)}
        ]
        @meta_tags << {property: "article:author", content: "https://#{@story.user.mastodon_instance}/@#{@story.user.mastodon_username}"} if @story.user.mastodon_username.present?

        @merged_stories = [@story, *@story.topic.stories_headline_first.excluding(@story).not_deleted(@user).mod_single_preload?(@user).for_presentation.includes(:votes)]
        @comments = Comment.story_threads(@merged_stories).for_presentation.load_async
        load_user_votes

        render action: "show"
      }
      format.json {
        @comments = Comment.story_threads(@story.topic.stories_headline_first).for_presentation.preload_headline.includes(:parent_comment)
        render json: @story.as_json(with_comments: @comments)
      }
    end
  end

  def undelete
    if !(@story.is_editable_by_user?(@user) &&
    @story.is_undeletable_by_user?(@user))
      flash[:error] = "You cannot edit that story."
      return redirect_to "/"
    end

    update_story_attributes
    @story.is_deleted = false
    @story.editor = @user

    if @story.save
      Keystore.increment_value_for("user:#{@story.user.id}:stories_deleted", -1)
    end

    redirect_to Routes.title_path @story
  end

  def update
    if !@story.is_editable_by_user?(@user)
      flash[:error] = "You cannot edit that story."
      return redirect_to "/"
    end

    @story.last_edited_at = Time.current
    @story.is_deleted = false
    @story.editor = @user
    update_story_attributes

    if @story.save
      if @story.saved_change_to_url?
        CreateStoryCardJob.perform_later(@story)
      end

      redirect_to Routes.title_path @story
    else
      render action: "edit"
    end
  end

  def unvote
    if !(@story = find_story) || @story.is_gone?
      return render plain: "can't find story", status: 400
    end

    Vote.on(story: @story, vote: 0, user: @user)

    render plain: "ok"
  end

  def upvote
    if !(@story = find_story) || @story.is_gone?
      return render plain: "can't find story", status: 400
    end

    if @story.subhead?
      return render plain: "story has been merged", status: 400
    end

    Vote.on(story: @story, vote: 1, user: @user)

    render plain: "ok"
  end

  def flag
    if !(@story = find_story) || @story.is_gone?
      return render plain: "can't find story", status: 400
    end

    if !Vote::STORY_REASONS[params[:reason]]
      return render plain: "invalid reason", status: 400
    end

    if !@user.can_flag?(@story)
      return render plain: "not permitted to flag", status: 400
    end

    Vote.on(story: @story, vote: -1, user: @user, reason: params[:reason])
    HiddenStory.hide_story_for_user(@story, @user)

    render plain: "ok"
  end

  def hide
    error =
      if !(story = find_story)
        "Can't find story"
      elsif story.subhead?
        "Story has been merged"
      end

    if error
      respond_to do |format|
        format.html {
          flash[:error] = error
          redirect_to "/"
        }
        format.json {
          render json: {message: error}, status: 400
        }
      end
      return
    end

    HiddenStory.hide_story_for_user(story, @user)

    respond_to do |format|
      format.html {
        flash[:success] = "Story hidden."
        redirect_back_or_to Routes.title_path(story)
      }
      format.json {
        render json: {hidden: true, nextAction: story_unhide_path(story.short_id)}, status: :ok
      }
    end
  end

  def unhide
    if !(story = find_story)
      error = "Can't find story"

      respond_to do |format|
        format.html {
          flash[:error] = error
          redirect_to "/"
        }
        format.json {
          render json: {message: error}, status: 400
        }
      end
      return
    end

    HiddenStory.unhide_story_for_user(story, @user)

    respond_to do |format|
      format.html {
        flash[:success] = "Story unhidden."
        redirect_back_or_to Routes.title_path(story)
      }
      format.json {
        render json: {hidden: false, nextAction: story_hide_path(story.short_id)}, status: :ok
      }
    end
  end

  def save
    error =
      if !(story = find_story)
        "Can't find story"
      elsif story.subhead?
        "Story has been merged"
      end

    if error
      respond_to do |format|
        format.html {
          flash[:error] = error
          redirect_to "/"
        }
        format.json {
          render json: {message: error}, status: 400
        }
      end
      return
    end

    SavedStory.save_story_for_user(story.id, @user.id)

    respond_to do |format|
      format.html {
        flash[:success] = "Story saved."
        redirect_back_or_to Routes.title_path(story)
      }
      format.json {
        render json: {saved: true, nextAction: story_unsave_path(story.short_id)}, status: :ok
      }
    end
  end

  def unsave
    if !(story = find_story)
      error = "Can't find story."

      respond_to do |format|
        format.html {
          flash[:error] = error
          redirect_to "/"
        }
        format.json {
          render json: {message: error}, status: 400
        }
      end
      return
    end

    SavedStory.where(user_id: @user.id, story_id: story.id).delete_all

    respond_to do |format|
      format.html {
        flash[:success] = "Story unsaved."
        redirect_back_or_to Routes.title_path(story)
      }
      format.json {
        render json: {saved: false, nextAction: story_save_path(story.short_id)}, status: :ok
      }
    end
  end

  def check_url_dupe
    raise ActionController::ParameterMissing.new("No URL") if params.dig(:story, :url).blank?
    @story = Story.new(user: @user)
    update_story_attributes
    update_resubmit_comment_attributes
    @story.check_already_posted_recently?

    respond_to do |format|
      linking_comments = Link.recently_linked_from_comments(@story.url)
      format.html {
        return render partial: "stories/form_errors", layout: false,
          content_type: "text/html", locals: {
            linking_comments: linking_comments,
            story: @story
          }
      }
      # json: https://github.com/lobsters/lobsters/pull/555
      format.json {
        similar_stories = @story.public_similar_stories(@user).map(&:as_json)
        render json: @story.as_json.merge(similar_stories: similar_stories)
      }
    end
  end

  def disown
    if !((@story = find_story) && @story.disownable_by_user?(@user))
      return render plain: "can't find story", status: 400
    end

    InactiveUser.disown! @story

    redirect_to Routes.title_path @story
  end

  private

  def story_params
    ps = params.require(:story).permit(:title, :url, :description, :user_is_author, :user_is_following, tags: [])
    ps[:tags] = Tag.where(tag: ps[:tags] || @story.tags.map(&:tag), active: true)
    ps
  end

  def update_story_attributes
    @story.tags_was = @story.tags.to_a
    @story.attributes = if @story.url_is_editable_by_user?(@user)
      story_params
    else
      story_params.except(:url)
    end
  end

  def update_resubmit_comment_attributes
    if @story.is_resubmit?
      @comment = @story.comments.new(user: @user)
      @comment.comment = params[:comment]
      @comment.hat = @user.wearable_hats.find_by(short_id: params[:hat_id])
    end
  end

  def find_user_story
    @story = if @user.is_moderator?
      Story.where(short_id: params[:story_id] || params[:id]).first
    else
      Story.where(user_id: @user.id, short_id: params[:story_id] || params[:id]).first
    end

    if !@story
      flash[:error] = "Could not find story or you are not authorized " \
        "to manage it."
      redirect_to "/"
      false
    end
  end

  def load_user_votes
    if @user
      vote = Vote.find_by(user: @user, story: @story, comment: nil)
      @story.current_vote = vote&.vote
      @story.current_vote_reason = vote&.reason

      @story.is_hidden_by_cur_user = @story.is_hidden_by_user?(@user)
      @story.is_saved_by_cur_user = @story.is_saved_by_user?(@user)
      @unread_counts = @ribbon.unread_counts(@merged_stories)
    end

    @comments = CommentVoteHydrator.new(@comments, @user)
  end

  def verify_user_can_submit_stories
    if !@user.can_submit_stories?
      flash[:error] = "You are not allowed to submit new stories."
      redirect_to "/"
    end
  end

  def track_story_reads
    @story = Story.where(short_id: params[:id]).mod_single_preload?(@user).first!
    @ribbon = ReadRibbon.where(user: @user, story: @story).first_or_initialize
    yield
    @ribbon.bump
  end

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
