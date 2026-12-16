class SavedStoriesController < ApplicationController
  before_action :require_logged_in_user_or_400
  before_action :find_story

  def create
    SavedStory.save_story_for_user(@story, @user)

    respond_to do |format|
      format.html {
        flash[:success] = "Story saved."
        redirect_back_or_to Routes.title_path(@story)
      }
      format.json {
        render json: {saved: true, nextAction: story_unsave_path(@story.short_id)}, status: :ok
      }
    end
  end

  def destroy
    SavedStory.unsave_story_for_user(@story, @user)

    respond_to do |format|
      format.html {
        flash[:success] = "Story unsaved."
        redirect_back_or_to Routes.title_path(@story)
      }
      format.json {
        render json: {saved: false, nextAction: story_save_path(@story.short_id)}, status: :ok
      }
    end
  end

  private

  def find_story
    @story = Story.find_by(short_id: params[:story_id])
    return if @story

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
  end
end
