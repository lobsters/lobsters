require "rails_helper"

describe "messages", type: :request do
  let(:sender) { create(:user) }
  let(:recipient) { create(:user) }
  let(:hat) { create(:hat, user: sender) }

  before do
    sign_in sender
  end

  context "create" do
    it "lets users send messages to each other" do
      expect {
        post "/messages", params: {
          message: {
            recipient_username: recipient.username,
            subject: "hello",
            body: "I would like to subscribe to your newsletter"
          }
        }
      }.to(change { Message.count }.by(1))

      expect(recipient.received_messages.last.subject).to eq("hello")
    end

    it "sets hats on messages" do
      post "/messages", params: {
        message: {
          recipient_username: recipient.username,
          subject: "hello",
          body: "I would like to subscribe to your newsletter",
          hat_id: hat.short_id
        }
      }
      m = recipient.received_messages.last
      expect(m.subject).to eq("hello")
      expect(m.hat).to eq(hat)
    end
  end

  context "show" do
    it "refuses a message the viewer deleted" do
      sent = create(:message, author: sender, recipient: recipient, subject: "sent away", deleted_by_author: true)
      received = create(:message, author: recipient, recipient: sender, subject: "thrown out", deleted_by_recipient: true)
      kept = create(:message, author: recipient, recipient: sender, subject: "still here", deleted_by_author: true)

      get "/messages/#{sent.short_id}"
      expect(response).to redirect_to("/messages")

      get "/messages/#{received.short_id}"
      expect(response).to redirect_to("/messages")

      get "/messages/#{kept.short_id}"
      expect(response.body).to include("still here")
    end
  end

  context "destroy" do
    it "deletes a message once both sides have deleted it" do
      message = create(:message, author: sender, recipient: recipient, deleted_by_recipient: true)
      notification = recipient.notifications.create!(notifiable: message)

      delete "/messages/#{message.short_id}"

      expect(response).to redirect_to("/messages/sent")
      expect(Message.where(id: message.id)).to be_empty
      expect(Notification.where(id: notification.id)).to be_empty
    end

    it "deletes the notification of a message its recipient deleted" do
      message = create(:message, author: recipient, recipient: sender, subject: "delete me")
      sender.notifications.create!(notifiable: message)

      delete "/messages/#{message.short_id}"
      get "/inbox/all"

      expect(response.body).not_to include("delete me")
      expect(Notification.where(user: sender)).to be_empty
      expect(message.reload).to be_deleted_by_recipient
    end
  end
end
