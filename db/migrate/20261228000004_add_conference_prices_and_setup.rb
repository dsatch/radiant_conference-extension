# Early-bird prices and prices for non-members, and the guided setup's
# answers (Dean, 28 December 2026).
class AddConferencePricesAndSetup < ActiveRecord::Migration[8.0]
  PRICES = %i[early_bird_price non_member_price non_member_early_bird_price].freeze

  def up
    PRICES.each { |column| add_column :groups, column, :integer, if_not_exists: true }
    create_table :conference_setup_answers, if_not_exists: true do |t|
      t.text :answers
      t.timestamps
    end
    RadiantConference::Settings.store_defaults
  end

  def down
    drop_table :conference_setup_answers
    PRICES.each { |column| remove_column :groups, column }
  end
end
