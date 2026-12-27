# The conferences that have been finished (RadiantConference::Finish; Dean,
# 28 December 2026): what became of their groups, and their spreadsheets.
class CreateFinishedConferences < ActiveRecord::Migration[8.0]
  def change
    create_table :finished_conferences, if_not_exists: true do |t|
      t.string   :name
      t.integer  :conference_group_id
      t.string   :groups_choice
      t.integer  :asset_id
      t.datetime :sheet_saved_at
      t.text     :details
      t.timestamps
    end
    add_index :finished_conferences, :conference_group_id, if_not_exists: true
  end
end
