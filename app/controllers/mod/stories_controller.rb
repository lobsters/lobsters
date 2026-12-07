class Mod::StoriesController < Mod::ModController
  include StoryFinder

  before_action :find_story!
  before_action :find_merge_topic
  before_action :show_title_h1
  before_action only: [:destroy, :undelete, :update] do
    @topic_story_ids_was = @story.topic.stories.ids
  end
  after_action only: [:destroy, :undelete, :update] do
    refill_story_page_cache @story, is_moderator: true, topic_story_ids_was: @topic_story_ids_was
  end

  def edit
    @title = "Edit Story"

    if @story.subhead?
      User.update_counters @story.user_id, karma: (@story.votes.count * -2)
    end
  end

  def update
    @story.last_edited_at = Time.current
    @story.is_deleted = false
    @story.editor = @user
    update_story_attributes

    if save_with_topic_changes
      redirect_to Routes.title_path @story
    else
      render action: "edit"
    end
  end

  def undelete
    @story.is_deleted = false
    @story.editor = @user
    update_story_attributes

    if save_with_topic_changes
      Keystore.increment_value_for("user:#{@story.user.id}:stories_deleted", -1)
    end

    redirect_to Routes.title_path @story
  end

  def destroy
    update_story_attributes

    if @story.user_id != @user.id && @story.moderation_reason.blank?
      @story.errors.add(:moderation_reason, message: "is required")
      return render action: "edit"
    end

    @story.is_deleted = true
    @story.editor = @user

    if save_with_topic_changes
      Keystore.increment_value_for("user:#{@story.user.id}:stories_deleted")
      Mastodon.delete_post(@story)
      redirect_to Routes.title_path @story
    else
      render action: "edit"
    end
  end

  private

  def story_params
    ps = params.require(:story).permit(
      :title, :url, :description, :moderation_reason,
      :merge_story_short_id, :is_unavailable, :user_is_author, :user_is_following,
      tags: []
    )
    ps[:merge_story_short_id]&.strip!
    ps[:tags] = Tag.where(tag: ps[:tags] || @story.tags.map(&:tag))
    ps
  end

  def update_story_attributes
    @story.tags_was = @story.tags.to_a
    @story.attributes = story_params.except(:merge_story_short_id)
  end

  def find_merge_topic
    @merge_story_short_id = params.dig(:story, :merge_story_short_id)
    return if @merge_story_short_id.blank?

    route = Routes.recognize(@merge_story_short_id)
    short_id = route[:story_id] || (route[:id] if route[:controller] == "stories") || @merge_story_short_id
    @topic = Topic.find_by_short_id(short_id)
  end

  def save_with_topic_changes
    return false unless @story.valid?

    if @topic
      @topic.merge!(@story)
    elsif @merge_story_short_id.blank?
      @story.topic.unmerge!(@story)
    else
      @story.save!
    end
    true
  rescue ActiveRecord::RecordInvalid => e
    raise unless e.record == @story

    false
  end
end
