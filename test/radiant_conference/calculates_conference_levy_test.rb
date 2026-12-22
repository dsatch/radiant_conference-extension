require "test_helper"

class CalculatesConferenceLevyTest < Minitest::Test
  include ConferenceFixtures

  def test_full_conference_for_one
    sub = price(subscription([1, 2, 3, 4]), { "conference_day_3_option" => "32", "conference_day_4_option" => "41" })
    # 450 full price, plus the extra levies of day 4 (15), option 32 (20) and option 41 (45)
    assert_equal 530, sub.levy
    assert_equal [1, 2, 3, 4, 32, 41], sub.group_ids
    assert_equal [], sub.partner_group_ids
    assert sub.saved
  end

  def test_full_conference_for_a_couple
    sub = price(subscription([1, 2, 3, 4], couple: true),
                { "conference_day_3_option" => "32", "conference_day_4_partner_option" => "41" })
    # 2 x 450, plus day 4 (15, counted once) and option 32 (20), plus the partner's option 41 (45)
    assert_equal 980, sub.levy
    assert_equal [41], sub.partner_group_ids
  end

  def test_days_for_one
    sub = price(subscription([2, 4]), { "conference_day_4_option" => "42" })
    # 120 + 160 for the days, 10 for option 42, 25 day registration fee
    assert_equal 315, sub.levy
    assert_equal [2, 4, 42], sub.group_ids
  end

  def test_days_for_a_couple
    sub = price(subscription([3], couple: true),
                { "conference_day_3_option" => "32", "conference_day_3_partner_option" => "31" })
    # 2 x 150 for the day, 30 for option 32, 0 for option 31, 2 x 25 day registration fee
    assert_equal 380, sub.levy
    assert_equal [3, 32], sub.group_ids
    assert_equal [31], sub.partner_group_ids
  end

  def test_partner_options_are_ignored_for_one_person
    sub = price(subscription([4]), { "conference_day_4_partner_option" => "41" })
    assert_equal 185, sub.levy
    assert_equal [], sub.partner_group_ids
  end

  # With no full price, choosing the full conference prices by the day,
  # and its day registration fee is counted twice: once on its own and once
  # as one of the chosen groups. This is how the rules have always worked.
  def test_full_conference_without_a_full_price
    sub = price(subscription([1, 2]), full_price: 0)
    assert_equal 170, sub.levy
  end

  def test_groups_outside_the_conference_are_not_charged
    assert_equal 145, price(subscription([99, 2])).levy
  end

  def test_ids_can_be_strings
    sub = price(subscription(%w[2 4]), { "conference_day_4_option" => "42" })
    assert_equal 315, sub.levy
    assert_equal ["2", "4", 42], sub.group_ids
  end

  def test_the_rules_are_unchanged_from_the_controller
    controller = File.read(File.expand_path("../../legacy/app/controllers/conference_subscriptions_controller.rb", __dir__))
    ported = File.read(File.expand_path("../../lib/radiant_conference/calculates_conference_levy.rb", __dir__))
    body = ->(source, signature) do
      lines = source.lines.map(&:strip)
      start = lines.index { |line| line.start_with?(signature) }
      depth = 0
      lines[start..].take_while do |line|
        depth += 1 if line.match?(/\A(def|if|unless)\b|\bdo\b(\s*\|.*\|)?\z/)
        depth -= 1 if line == "end"
        depth.positive?
      end.drop(1).reject(&:empty?)
    end
    original = body.(controller, "def update_subscription_levy_and_group_ids_from_params").map { |line| line.gsub("Group.", "groups.") }
    assert_equal original, body.(ported, "def self.update_subscription_levy_and_group_ids_from_params")
  end
end
