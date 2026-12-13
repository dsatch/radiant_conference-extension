require "date"

# Registrations for the export tests, built fresh each time because the
# exports change payment method text in place. Loaded by the tests and by
# the separate Ruby that runs the old code.
module ExportFixtures
  Group = Struct.new(:id, :name)
  Reader = Struct.new(:nzffa_membership_id, :name, :email, :phone, :postal_address_string, :post_city, :groups, :conference_subscription)
  Subscription = Struct.new(:id, :member_name, :partner_name, :payment_method, :paid_amount, :paid_at,
                            :notes, :do_not_publish_contact_details, :first_conference, :pickup_from_incoming_flight,
                            :pickups_from_to_conference, :registered_for_groups, :partner_registered_for_groups,
                            :day_option_groups, :group_ids, :single_or_couple, :partner_group_ids) do
    def couple? = single_or_couple == "couple"
    def has_group?(id) = group_ids.to_a.map(&:to_i).include?(id)
    # The model's rule, given which groups are day options.
    def partner_has_group?(id) = couple? && (partner_group_ids.to_a.map(&:to_i).include?(id) || !ExportFixtures::OPTION_IDS.include?(id))
  end

  OPTION_IDS = [21, 22, 31].freeze

  def self.build
    g = ->(id, name) { Group.new(id, name) }
    holder, day1, day2 = g.(1, "Conference 2027"), g.(2, "Day 1"), g.(3, "Day 2")
    trip, dinner, tour = g.(21, "Field trip"), g.(22, "Dinner"), g.(31, "Mill tour")
    branch = g.(99, "Waikato branch")
    paid = Time.new(2026, 11, 3, 9, 30, 0, "+13:00")
    readers = [
      Reader.new(101, "Ann Ash", "ann@example.org", "06 123", "1 Mill Rd, Whanganui", "Whanganui", [holder, day1, day2, trip, branch],
        Subscription.new(5, "", nil, +"online", 450, paid, "Vegetarian", true, false, nil, "Yes",
          [day1, trip, day2], [], [trip], [1, 2, 21, 3], "single", [])),
      Reader.new(102, "Jo Smith", "jo@example.org", nil, "RD 2, Hāwera", "Hāwera", [holder, day1, day2, trip, dinner],
        Subscription.new(6, "Joanne Smith", "Sam Smith", +"online", 900, paid, "", false, true, "NZ123", nil,
          [day1, trip, day2], [day1, dinner, day2], [trip], [1, 2, 21, 3], "couple", [22])),
      Reader.new(103, "Bo Tait", "bo@example.org", "07 555", "", "Taupō", [day1, tour],
        Subscription.new(7, nil, "Kim Tait", +"cheque", 240, paid, nil, nil, nil, nil, nil,
          [day1], [day1, tour], [], [2], "couple", [31])),
      Reader.new(104, "Cy Unpaid", "cy@example.org", "", "", nil, [day2],
        Subscription.new(8, "  ", nil, nil, nil, nil, nil, nil, nil, nil, nil,
          [day2], [], [], [3], "single", [])),
      Reader.new(105, "Di Couple", "di@example.org", "09 1", "Auckland", "Auckland", [day2],
        Subscription.new(9, nil, "Ed Couple", +"online", 300, paid, "Late", nil, nil, nil, nil,
          [day2], [day2], [], [3], "couple", [])),
      Reader.new(106, "No Registration", "no@example.org", nil, nil, nil, [day1], nil)
    ]
    { holder: holder, groups: { 1 => holder, 2 => day1, 3 => day2, 21 => trip, 31 => tour }, readers: readers }
  end
end
