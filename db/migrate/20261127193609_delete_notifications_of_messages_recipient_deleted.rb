class DeleteNotificationsOfMessagesRecipientDeleted < ActiveRecord::Migration[8.1]
  def up
    Notification
      .of_messages
      .where(notifiable_id: Message.where(deleted_by_recipient: true).select(:id))
      .delete_all
  end

  def down
  end
end
