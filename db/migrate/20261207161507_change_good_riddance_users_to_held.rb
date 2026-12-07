class ChangeGoodRiddanceUsersToHeld < ActiveRecord::Migration[8.1]
  def up
    User.where(state: "deactivated").where("email LIKE '%@lobsters.example'").update_all(state: "held")
  end

  def down
    User.where(state: "held").update_all(state: "deactivated")
  end
end
