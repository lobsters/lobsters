# never create test/test on a server, script/setup-ubuntu sets these
admin = if Rails.env.production?
  {
    username: ENV.fetch("ADMIN_USERNAME"),
    email: ENV.fetch("ADMIN_EMAIL"),
    password: ENV.fetch("ADMIN_PASSWORD")
  }
else
  {username: "test", email: "test@example.com", password: "test"}
end

# all or nothing, so a mistake in the settings above can be fixed and rerun
ActiveRecord::Base.transaction do
  pwd = SecureRandom.base58
  User.create!(
    username: "System",
    email: "system@example.com",
    password: pwd,
    password_confirmation: pwd,
    created_at: User::NEW_USER_DAYS.days.ago
  )
  User.create!(
    username: "inactive-user",
    email: "inactive-user@example.com",
    password: pwd,
    password_confirmation: pwd,
    created_at: User::NEW_USER_DAYS.days.ago
  )

  User.create!(
    **admin,
    password_confirmation: admin[:password],
    is_admin: true,
    is_moderator: true,
    karma: [
      User::MIN_KARMA_TO_SUGGEST,
      User::MIN_KARMA_TO_FLAG,
      User::MIN_KARMA_TO_SUBMIT_STORIES,
      User::MIN_KARMA_FOR_INVITATION_REQUESTS
    ].max,
    created_at: User::NEW_USER_DAYS.days.ago
  )

  c = Category.create!(category: "Category")
  Tag.create!(category: c, tag: "test")
end

Rails.logger.debug "created:"
Rails.logger.debug { "  * an admin with username #{admin[:username]}" }
Rails.logger.debug "  * inactive-user for disowned comments by deleted users"
Rails.logger.debug "  * a test tag"
Rails.logger.debug
Rails.logger.debug "If this is a dev environment, you probably want to run `rails fake_data`"
Rails.logger.debug "If this is production, edit your category and tag on-site."
