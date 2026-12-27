require "test_helper"

# Which price someone pays, and what a group is called when its name is taken.
class PricesAndNamesTest < Minitest::Test
  Rate = RadiantConference::Rate
  Names = RadiantConference::GroupNames

  def price(early:, outside:, **prices)
    blank = { conference_price: 100, early_bird_price: nil, non_member_price: nil, non_member_early_bird_price: nil }
    Rate.new(early:, outside:).price(blank.merge(prices))
  end

  def test_each_rate_has_its_price
    all = { early_bird_price: 80, non_member_price: 150, non_member_early_bird_price: 130 }
    assert_equal [100, 80, 150, 130], [[false, false], [true, false], [false, true], [true, true]].map { |early, outside| price(early:, outside:, **all) }
  end

  def test_a_blank_price_is_the_same_as_the_usual_one
    assert_equal 100, price(early: true, outside: true)
    assert_equal 80, price(early: true, outside: true, early_bird_price: 80)
    assert_equal 150, price(early: true, outside: true, early_bird_price: 80, non_member_price: 150), "not the members' early-bird price"
    assert_equal 0, price(early: true, outside: false, early_bird_price: 0), "0 is free, not blank"
    assert_nil price(early: true, outside: true, conference_price: nil)
  end

  def test_a_taken_name_has_the_conferences_added
    free = ->(*taken) { Names.free("Dinner", conference: "Conference 2027", day: "Friday") { !taken.include?(_1) } }
    names = ["Dinner", "Dinner (Conference 2027)", "Dinner (Friday, Conference 2027)", "Dinner (Friday 2, Conference 2027)", "Dinner (Friday 3, Conference 2027)"]
    names.each_with_index { |name, i| assert_equal name, free[*names.first(i)] }
    names.each { |name| assert_equal "Dinner", Names.plain(name, conference: "Conference 2027") }
  end

  def test_only_what_was_added_is_left_out
    assert_equal "Dinner (bring wine)", Names.plain("Dinner (bring wine)", conference: "Conference 2027")
    assert_equal "Dinner (Conference 2026)", Names.plain("Dinner (Conference 2026)", conference: "Conference 2027")
    assert_equal "Dinner (x)", Names.plain("Dinner (x)", conference: nil)
    assert_equal "Walk", Names.plain("Walk (Taupo (North) 2027)", conference: "Taupo (North) 2027")
  end
end
