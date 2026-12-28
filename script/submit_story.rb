#!/usr/bin/env ruby

# Submit a story from the command line, on the server or your dev machine:
#
#   script/submit_story.rb --user alice --tags ruby,rails --url https://example.com/post
#   script/submit_story.rb --user alice --tags ask --title "What are you reading?" --text-file post.md
#
# It follows the same rules as the form at /stories/new. Prints the new story's URL and exits 0, or
# prints why it was rejected and exits 1. See --help for all the options.
#
# There's no password: anyone who can run this can already write to the database. It uses the
# RAILS_ENV environment, so development unless you set it.

require "optparse"

class SubmitStory
  class Rejected < StandardError; end

  def self.parse(argv)
    options = {tags: []}
    parser = OptionParser.new do |o|
      o.banner = "Usage: script/submit_story.rb --user NAME --tags TAG,TAG (--url URL | --title TITLE --text TEXT) [options]"
      o.on("--user NAME", "username to submit as (required)") { options[:username] = it }
      o.on("--tags TAGS", Array, "comma-separated tags (required)") { options[:tags] = it }
      o.on("--url URL", "link to submit") { options[:url] = it }
      o.on("--title TITLE", "title, fetched from the URL if you leave it out") { options[:title] = it }
      o.on("--text TEXT", "Markdown text, required if there's no URL") { options[:text] = it }
      o.on("--text-file FILE", "read the text from a file, or - for stdin") { options[:text] = (it == "-") ? $stdin.read : File.read(it) }
      o.on("--comment TEXT", "comment, required to resubmit an older story") { options[:comment] = it }
      o.on("--author", "the user is the author of the story") { options[:author] = true }
      o.on("--follow", "notify the user of replies") { options[:follow] = true }
      o.on("--dry-run", "check the story without submitting it") { options[:dry_run] = true }
    end
    extra = parser.parse(argv)

    raise OptionParser::InvalidArgument, extra.join(" ") if extra.any?
    raise OptionParser::MissingArgument, "--user" if options[:username].to_s.empty?
    raise OptionParser::MissingArgument, "--tags" if options[:tags].empty?
    raise OptionParser::MissingArgument, "--url or --text" if options[:url].to_s.empty? && options[:text].to_s.empty?
    raise OptionParser::MissingArgument, "--title" if options[:url].to_s.empty? && options[:title].to_s.empty?
    options
  end

  def initialize(username:, tags:, url: nil, title: nil, text: nil, comment: nil, author: false, follow: false, dry_run: false)
    @username = username
    @tag_names = tags.map(&:strip).uniq
    @url = url.presence
    @title = title.presence
    @text = text
    @comment_text = comment
    @author = author
    @follow = follow
    @dry_run = dry_run
  end

  # Returns the saved story, or an unsaved one for a dry run. This parallels StoriesController#create.
  def call
    user = find_user
    story = Story.new(
      user:,
      url: @url,
      title: @title,
      description: @text,
      tags: find_tags,
      user_is_author: @author,
      user_is_following: @follow,
      previewing: @dry_run # validations don't send mod mail
    )
    fetch_title(story) if @title.nil?

    if story.already_posted_recently?
      raise Rejected, "This URL has already been submitted recently: #{Routes.title_url(story.most_recent_similar)}"
    end

    comment = nil
    if story.is_resubmit?
      if @comment_text.blank?
        raise Rejected, "This URL was submitted before, add a --comment to resubmit it: #{Routes.title_url(story.most_recent_similar)}"
      end
      comment = story.comments.new(user:, comment: @comment_text)
    end

    # not in the transaction, because rejecting a new user can start a discussion with the mods
    reject_invalid story
    return story if @dry_run

    Story.transaction do
      story.save!
      comment&.save!
    end

    SendWebmentionJob.set(wait: 5.minutes).perform_later(story) if !Rails.env.development?
    CreateStoryCardJob.perform_later(story)
    CachePageJob.perform_later(Routes.title_path(story))
    story
  rescue ActiveRecord::RecordInvalid => e
    raise Rejected, e.record.errors.full_messages.join("\n")
  end

  private

  def find_user
    user = User.find_by(username: @username)
    raise Rejected, "There's no user named #{@username}" if user.nil?
    raise Rejected, "#{user.username} is banned or deactivated" if !user.is_active?
    raise Rejected, "#{user.username} is not allowed to submit new stories" if !user.can_submit_stories?
    @user = user
  end

  def find_tags
    tags = Tag.active.where(tag: @tag_names).to_a
    unknown = @tag_names.map(&:downcase) - tags.map { it.tag.downcase }
    raise Rejected, "Unknown or inactive tag(s): #{unknown.join(", ")}" if unknown.any?

    # Story raises on these
    forbidden = tags.reject { it.can_be_applied_by?(@user) }
    raise Rejected, "#{@user.username} can't use tag(s): #{forbidden.map(&:tag).join(", ")}" if forbidden.any?
    tags
  end

  # like visiting /stories/new?url=
  def fetch_title(story)
    fetched = story.fetched_attributes
    raise Rejected, "Couldn't fetch a title from #{story.url}, add a --title" if fetched[:title].blank?
    story.title = fetched[:title]
    story.url = fetched[:url] if fetched[:url].present? # canonical url
  end

  def reject_invalid(story)
    return if story.valid?

    messages = story.errors.full_messages
    if story.new_user_acculturation_error
      messages << "This started a discussion with the moderators, see the user's inbox."
    end
    raise Rejected, messages.join("\n")
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    options = SubmitStory.parse(ARGV)
  rescue OptionParser::ParseError, SystemCallError => e
    abort "#{e.message}\nSee script/submit_story.rb --help"
  end

  require File.expand_path("../../config/environment", __FILE__)

  begin
    story = SubmitStory.new(**options).call
    if options[:dry_run]
      puts "OK, not submitted: #{story.title} #{story.url}".strip
    else
      puts Routes.title_url(story)
    end
  rescue SubmitStory::Rejected => e
    abort e.message
  end
end
