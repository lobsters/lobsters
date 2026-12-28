# frozen_string_literal: true

class FetchEmailBlocklistJob < ApplicationJob
  queue_as :default

  BLOCKLIST_URL = "https://api.github.com/repos/disposable-email-domains/disposable-email-domains/contents/disposable_email_blocklist.conf"
  STORAGE_PATH = Rails.root.join("storage/disposable_email_blocklist.conf")

  def perform
    response = request_blocklist

    if response.nil? || response.body.nil?
      raise "Failed to fetch email blocklist from #{BLOCKLIST_URL}, response: #{response.inspect}"
    end

    email_blocklist_content = decode_response(response)
    write_blocklist(email_blocklist_content)
  end

  private

  def request_blocklist
    Sponge.new.fetch(BLOCKLIST_URL)
  end

  # File is returned encoded via Base64
  # This method decodes the Base64-encoded content
  def decode_response(response)
    blocklist = JSON.parse(response.body)

    # raise rather than overwrite a good blocklist with nothing
    raise "Unexpected email blocklist response from #{BLOCKLIST_URL}" unless valid_response?(blocklist)

    Base64.decode64(blocklist["content"])
  end

  def valid_response?(blocklist)
    return false if blocklist["content"].blank?
    return false unless blocklist["encoding"] == "base64"
    return false unless blocklist["type"] == "file"

    true
  end

  def write_blocklist(email_blocklist_content)
    unless Dir.exist?("storage")
      Dir.mkdir("storage")
    end
    File.write(STORAGE_PATH, email_blocklist_content)
  end
end
