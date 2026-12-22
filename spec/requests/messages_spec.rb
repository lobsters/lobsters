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

  context "deleted messages" do
    let!(:message) do
      create(
        :message,
        author: sender,
        recipient: recipient,
        subject: "private subject",
        body: "secret body marker"
      )
    end
    let!(:notification) { create(:notification, user: recipient, notifiable: message) }

    it "hides a deleted message from the recipient on its URL and in /inbox/all" do
      sign_in recipient

      delete "/messages/#{message.short_id}"
      expect(response).to redirect_to("/messages")
      expect(message.reload.deleted_by_recipient?).to be true

      get "/messages/#{message.short_id}"
      expect(response).to redirect_to("/messages")
      expect(flash[:error]).to eq("Could not find message.")

      get "/inbox/all"
      expect(response).to be_successful
      expect(response.body).not_to include("secret body marker")
      expect(response.body).not_to include("private subject")
    end

    it "still lets the author view a message deleted only by the recipient" do
      message.update!(deleted_by_recipient: true)

      get "/messages/#{message.short_id}"
      expect(response).to be_successful
      expect(response.body).to include("secret body marker")
    end
  end
end
