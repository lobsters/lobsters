# Local development version of the commands run in CI (check.yml).

return unless Rails.env.local?

require "open3"

desc "Local development version of the commands run in CI (check.yml)"
task :build do
  # endlessly struggling to match the CI env so dev builds fail and pass together
  ci_test_env = {
    "CI" => "true",
    "RAILS_ENV" => "test",
    "RUBYOPT" => "--yjit --enable-frozen-string-literal --debug-frozen-string-literal",
    "PARALLEL_TEST_FIRST_IS_1" => "true"
  }
  $stdout.sync = true
  failed = []
  step = ->(name, *command, fatal: false) do
    puts "\n◾ Running #{name}..."
    next if system(*command)
    abort "\n◾ Interrupted: #{name}" if $?.signaled? || $?.exitstatus == 130
    abort "\n◾ Failed: #{name}" if fatal
    failed << name
  end
  background_step = ->(name, *command) do
    thread = Thread.new { Open3.capture2e(*command) }
    -> do
      puts "\n◾ Running #{name}..."
      output, status = thread.value
      puts output
      failed << name unless status.success?
    end
  end

  step.call("test schema load", ci_test_env, "bin/rails", "db:purge", "db:schema:load", "parallel:load_schema", fatal: true)
  step.call("linter (Standard)", "bundle", "exec", "standardrb", "--fix-unsafely", fatal: true)

  background = [
    background_step.call("security check (Brakeman)", "bundle", "exec", "brakeman", "--quiet", "--no-summary", "--ensure-ignore-notes"),
    background_step.call("database consistency checks (DatabaseConsistency)", ci_test_env,
      "bundle", "exec", "database_consistency", "--config", ".database_consistency.ignore.yml"),
    background_step.call("Ruby version check of app and Dockerfile", "script/check_dockerfile_ruby_version.sh")
  ]
  step.call("tests (RSpec)", ci_test_env, "bundle", "exec", "turbo_tests")
  background.each(&:call)

  abort "\n◾ Failed: #{failed.join(", ")}" if failed.any?
  puts "\n◾ Build passed"
end
