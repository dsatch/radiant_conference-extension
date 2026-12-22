# The conference_subscriptions table and the groups' prices, as the old
# migrations (in legacy/db/migrate) left them. A site moving from the old
# extension already has them, so only what's missing is made.
class CreateConference < ActiveRecord::Migration[8.0]
  PRICES = %i[conference_price day_registration_fee extra_levy].freeze

  def up
    create_table :conference_subscriptions, if_not_exists: true do |t|
      t.integer :reader_id
      t.text :options
      t.string :single_or_couple, default: "single"
      t.timestamps null: true
      t.string :payment_method
      t.integer :paid_amount, default: 0
      t.datetime :paid_at
      t.integer :levy
      t.text :notes
      t.text :group_ids
      t.boolean :do_not_publish_contact_details, default: false
      t.boolean :first_conference, default: false
      t.string :pickup_from_incoming_flight
      t.string :pickups_from_to_conference
      t.text :partner_group_ids
      t.string :partner_name
      t.string :member_name
      t.integer :conference_group_id
    end
    add_index :conference_subscriptions, %i[conference_group_id reader_id], if_not_exists: true
    PRICES.each { |column| add_column :groups, column, :integer, if_not_exists: true }
    RadiantConference::Settings.store_defaults
  end

  def down
    drop_table :conference_subscriptions
    PRICES.each { |column| remove_column :groups, column }
  end
end
