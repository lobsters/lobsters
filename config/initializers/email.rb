if Rails.env.production?
  ActionMailer::Base.perform_deliveries = Rails.application.mail_enabled?
  ActionMailer::Base.smtp_settings = {
    address: ENV.fetch("SMTP_HOST", "127.0.0.1"),
    port: Integer(ENV.fetch("SMTP_PORT", 25)),
    domain: Rails.application.domain,
    enable_starttls_auto: (ENV["SMTP_STARTTLS_AUTO"] == "true"),
    user_name: ENV.fetch("SMTP_USERNAME", nil),
    password: ENV.fetch("SMTP_PASSWORD", nil)
  }
end
