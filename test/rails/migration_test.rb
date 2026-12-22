require "rails/test_helper"

# Moving a site over keeps what it has.
class MigrationTest < ActiveSupport::TestCase
  Registration = RadiantConference::Registration

  test "the migration can run on a site that has the table already" do
    registration = Registration.create!(reader_id: 1, group_ids: [3])
    version = ActiveRecord::MigrationContext.new(RadiantConference::Engine.root.join("db/migrate").to_s).migrations.first
    Radiant::Config["conference.receipt_label_hotel"] = "Staying at"
    ActiveRecord::Migration.suppress_messages { version.send(:migration).tap { _1.verbose = false }.migrate(:up) }
    assert_equal [3], registration.reload.group_ids
    assert_equal "Staying at", RadiantReader::Settings::ConfigRow.find_by(key: "conference.receipt_label_hotel").value
  end

  test "the old sites' group lists are read, ids as text included" do
    { "--- \n- \"3\"\n- 4\n" => [3, 4], "" => [], nil => [], "--- !ruby/object:Object {}\n" => [], "--- 5\n" => [] }.each do |stored, ids|
      registration = Registration.create!(reader_id: 1)
      Registration.where(id: registration.id).update_all(["group_ids = ?", stored])
      assert_equal ids, Registration.find(registration.id).group_ids
    end
  end
end
