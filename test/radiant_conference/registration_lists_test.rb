require "test_helper"
require_relative "../support/status_fixtures"

class RegistrationListsTest < Minitest::Test
  S = RadiantConference::RegistrationStatus
  L = RadiantConference::RegistrationLists

  Group = Struct.new(:id, :name, :ancestry, :position)
  Subscription = Struct.new(:id, :single_or_couple, :paid_at, :payment_method, :group_ids, :partner_group_ids)
  # group_ids: the reader's groups, as the old pages read them.
  Reader = Struct.new(:id, :conference_subscription, :group_ids)

  def groups = @groups ||= StatusFixtures::GROUPS.map { Group.new(*_1) }
  def holder = groups.first
  def conference_groups = groups.select { S.conference_group?(_1, holder) }

  # Readers with the groups the registrar's payment path joined
  # (ConferenceSubscriptionsController#create and #update): every group
  # and partner group of a paid registration.
  def readers(joined: ->(s) { s.group_ids + s.partner_group_ids })
    StatusFixtures::SUBSCRIPTIONS.map do |row|
      s = Subscription.new(*row)
      Reader.new(s.id, s, s.paid_at ? joined.(s).map(&:to_i) : [])
    end
  end

  # The old list and count for a group: its readers, counted by
  # Conference::BranchAdminExtension#index_with_conference_hook (ported
  # unchanged in RegistrationExports.group_count and RegistrationStatus).
  def old_list(readers, group)
    list = readers.select { _1.group_ids.include?(group.id) }
    count = list.sum do |r|
      s = r.conference_subscription
      S.has_group?(s, group.id) && S.partner_has_group?(s, group.id, groups:, holder:) ? 2 : 1
    end
    [list.map(&:id), count]
  end

  def new_list(readers, group)
    [L.readers_in(readers, group, groups:, holder:).map(&:id), L.count(readers, group, groups:, holder:)]
  end

  # Registration 10 says "Couple", which the code doesn't take as a couple,
  # yet has partner options (32, and day 2). The old pages counted its
  # reader in those groups but listed no row for them; now it isn't there.
  def test_lists_and_counts_match_the_old_pages_when_the_groups_were_joined
    differences = conference_groups.filter_map do |g|
      old, new = old_list(readers, g), new_list(readers, g)
      [g.id, old, new] unless old == new
    end
    assert_equal [[2, [[5, 6, 7, 10], 6], [[5, 6, 7], 5]], [32, [[6, 10], 2], [[6], 1]]], differences
    refute S.couple?(Subscription.new(*StatusFixtures::SUBSCRIPTIONS.assoc(10)))
  end

  # The old online payment didn't join the partner's options, so an option
  # only the partner chose lost them from its list and count. The lists no
  # longer read the groups, so how the payment was taken doesn't matter.
  def test_lists_dont_depend_on_the_groups_joined
    online = readers(joined: ->(s) { s.group_ids })
    assert_equal [[5, 6], 2], old_list(online, groups.find { _1.id == 21 }), "the old list missed 7's partner"
    assert_equal [[5, 6, 7], 3], new_list(online, groups.find { _1.id == 21 })
    assert_equal [[7], 1], old_list(online, groups.find { _1.id == 22 }), "the old list missed 6's partner"
    assert_equal [[6, 7], 2], new_list(online, groups.find { _1.id == 22 })
    nothing = readers(joined: ->(_) { [] })
    conference_groups.each { |g| assert_equal new_list(readers, g), new_list(nothing, g), g.id }
  end

  def test_who_is_attending
    sub = ->(id) { Subscription.new(*StatusFixtures::SUBSCRIPTIONS.assoc(id)) }
    group = ->(id) { groups.find { _1.id == id } }
    assert_equal [true, true], L.attending(sub.(6), group.(2), groups:, holder:), "a couple's day"
    assert_equal [true, false], L.attending(sub.(6), group.(32), groups:, holder:), "the member's option"
    assert_equal [false, true], L.attending(sub.(6), group.(31), groups:, holder:), "the partner's option"
    assert_equal [true, false], L.attending(sub.(5), group.(2), groups:, holder:), "a single registration"
    assert_equal [false, false], L.attending(sub.(8), group.(3), groups:, holder:), "unpaid"
    assert_equal [false, false], L.attending(sub.(10), group.(99), groups:, holder:), "not a conference group"
    assert_equal [false, false], L.attending(sub.(7), group.(3), groups:, holder:), "a day the member didn't choose"
  end

  # The old receipt listed, under the conference and each day in the
  # reader's groups, every option in them as "Your choice". Now each
  # person's options are listed apart; together they are the old list.
  def test_receipt_choices
    readers.each do |r|
      next unless r.conference_subscription.paid_at

      in_groups = groups.select { r.group_ids.include?(_1.id) }.sort_by { [_1.position, _1.id] }
      old = in_groups.select { S.conference_group?(_1, holder) && !S.day_option?(_1, holder) }.map do |head|
        [head.id, in_groups.select { |o| S.day_option?(o, holder) && S.parent_id(o) == head.id }.map(&:id).sort]
      end
      choices = L.receipt_choices(r.conference_subscription, groups:, holder:)
      new = choices.map { |c| [c.group.id, (c.member_options + c.partner_options).map(&:id).sort] }
      if r.id == 10
        assert_equal [[3, [31, 32]], [2, []]], old, "the partner options of a registration that isn't a couple"
        assert_equal [[3, [31]]], new
      else
        assert_equal old, new, "registration #{r.id}"
      end
    end
    six = L.receipt_choices(Subscription.new(*StatusFixtures::SUBSCRIPTIONS.assoc(6)), groups:, holder:)
    assert_equal [[1, [], []], [3, [32], [31]], [2, [21], [22]]],
                 six.map { |c| [c.group.id, c.member_options.map(&:id), c.partner_options.map(&:id)] }
  end
end
