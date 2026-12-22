require "test_helper"
require "json"
require "open3"
require "rbconfig"
require_relative "../support/status_fixtures"

class RegistrationStatusTest < Minitest::Test
  Status = RadiantConference::RegistrationStatus
  ROOT = File.expand_path("../..", __dir__)

  Group = Struct.new(:id, :name, :ancestry, :position)
  Subscription = Struct.new(:id, :single_or_couple, :paid_at, :payment_method, :group_ids, :partner_group_ids)

  def groups = StatusFixtures::GROUPS.map { |row| Group.new(*row) }
  def holder = groups.first
  def subscriptions = StatusFixtures::SUBSCRIPTIONS.map { |row| Subscription.new(*row) }

  # Loads the old ConferenceSubscription model and the group and reader
  # extensions in a separate Ruby. ActiveRecord is stubbed with the group
  # tree in memory: the ancestry gem's parent, parent_id, ancestors and
  # children, reader's position order, and the two finders the model uses,
  # with SQL's = and LIKE applied to the conditions as written.
  def old_results
    script = <<~'RUBY'
      require "json"
      root = ARGV[0]
      require File.join(root, "test/support/status_fixtures")
      module ActiveRecord; class Base
        def self.method_missing(*) = nil
        def self.respond_to_missing?(*) = true
        def initialize(attrs = {}) = attrs.each { |k, v| instance_variable_set("@#{k}", v); self.class.send(:attr_reader, k) }
      end; end
      module Conference; end
      class Group < ActiveRecord::Base
        def self.all_groups = @all ||= StatusFixtures::GROUPS.map { |id, name, ancestry, position| new(id: id, name: name, ancestry: ancestry, position: position) }
        def self.ordered(list) = list.sort_by { |g| [g.position, g.id] }
        def self.find(ids)
          raise "Couldn't find Group without an ID" if ids.nil?
          return ordered(ids.map { |i| find(i) }) if ids.is_a?(Array)
          all_groups.find { |g| g.id == ids.to_i } or raise "not found #{ids}"
        end
        def self.like(value, pattern) = !value.nil? && value.match?(/\A#{Regexp.escape(pattern).gsub("%", ".*").gsub("_", ".")}\z/)
        def self.find_all_by_id(ids, options = {})
          ids = Array(ids).map { |i| i.respond_to?(:id) ? i.id : i.to_i }
          sql, value = options[:conditions]
          list = all_groups.select { |g| ids.include?(g.id) }
          list = list.select { |g| sql == "ancestry = ?" ? g.ancestry == value : like(g.ancestry, value) } if sql
          ordered(list)
        end
        def self.conference_groups_holder = find(1)
        def ancestor_ids = ancestry.to_s.split("/").map(&:to_i)
        def parent_id = ancestor_ids.last
        def parent = parent_id && Group.find(parent_id)
        def ancestors = ancestor_ids.map { |i| Group.find(i) }
        def children = Children.new(self)
        class Children
          def initialize(parent) = @parent = parent
          def find_all_by_id(ids) = Group.find_all_by_id(ids).select { |g| g.parent_id == @parent.id }
        end
      end
      module Radiant; module Config; def self.[](*) = "1"; end; end
      load File.join(root, "legacy/lib/conference/group_extension.rb")
      Group.send(:include, Conference::GroupExtension)
      load File.join(root, "legacy/app/models/conference_subscription.rb")
      class Reader; def self.has_many(*) = nil; attr_accessor :sub; def conference_subscription = sub; end
      load File.join(root, "legacy/lib/conference/reader_extension.rb")
      Reader.send(:include, Conference::ReaderExtension)

      ids = StatusFixtures::IDS
      # Yes or no: for a top group the old day-option check gave nil, not false.
      out = { "groups" => Group.all_groups.map { |g| [g.id, !!g.is_conference_group?, !!g.is_conference_day_option?] } }
      out["subscriptions"] = StatusFixtures::SUBSCRIPTIONS.map do |id, soc, paid_at, method, gids, pids|
        s = ConferenceSubscription.new(id: id, single_or_couple: soc, paid_at: paid_at, payment_method: method, group_ids: gids, partner_group_ids: pids)
        reader = Reader.new.tap { |r| r.sub = s }
        { "couple" => s.couple?, "paid" => s.paid?, "online" => s.paid_online?, "registered" => !!reader.is_registered_for_conference?,
          "has" => ids.select { |i| s.has_group?(i) }, "partner_has" => ids.select { |i| s.partner_has_group?(i) },
          "days" => s.day_groups.map(&:id), "options" => s.day_option_groups.map(&:id),
          "partner_options" => s.partner_day_option_groups.map(&:id),
          "registered_for" => s.registered_for_groups.map(&:id), "partner_registered_for" => s.partner_registered_for_groups.map(&:id) }
      end
      out["no_subscription"] = !!Reader.new.is_registered_for_conference?
      puts JSON.generate(out)
    RUBY
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", script, ROOT)
    assert status.success?, err
    JSON.parse(out)
  end

  def new_results
    ids = StatusFixtures::IDS
    g, h = groups, holder
    out = { "groups" => g.map { |group| [group.id, Status.conference_group?(group, h), Status.day_option?(group, h)] } }
    out["subscriptions"] = subscriptions.map do |s|
      { "couple" => Status.couple?(s), "paid" => Status.paid?(s), "online" => Status.paid_online?(s), "registered" => Status.registered?(s),
        "has" => ids.select { |i| Status.has_group?(s, i) }, "partner_has" => ids.select { |i| Status.partner_has_group?(s, i, groups: g, holder: h) },
        "days" => Status.day_groups(s, groups: g, holder: h).map(&:id), "options" => Status.day_option_groups(s, groups: g, holder: h).map(&:id),
        "partner_options" => Status.partner_day_option_groups(s, groups: g).map(&:id),
        "registered_for" => Status.registered_for_groups(s, groups: g, holder: h).map(&:id),
        "partner_registered_for" => Status.partner_registered_for_groups(s, groups: g, holder: h).map(&:id) }
    end
    out["no_subscription"] = Status.registered?(nil)
    out
  end

  def test_matches_the_old_code
    old, new = old_results, new_results
    assert_equal old["groups"], new["groups"]
    assert_equal old["no_subscription"], new["no_subscription"]
    old["subscriptions"].zip(new["subscriptions"]).each_with_index do |(o, n), i|
      assert_equal o, n, "subscription #{StatusFixtures::SUBSCRIPTIONS[i].first}"
    end
  end

  def test_the_old_queries_are_still_the_ones_ported
    model = File.read(File.join(ROOT, "legacy/app/models/conference_subscription.rb"))
    assert_includes model, %(["ancestry = ?", Group.conference_groups_holder.id.to_s])
    assert_includes model, %(["ancestry like ?", "\#{Group.conference_groups_holder.id}/%"])
  end

  def test_days_and_options_in_position_order
    s = subscriptions[0]
    # Day 2 (position 1) comes before Day 1 (position 2).
    assert_equal [3, 31, 2, 21], Status.registered_for_groups(s, groups:, holder:).map(&:id)
  end

  def test_registered_means_paid
    assert Status.registered?(subscriptions[0])
    refute Status.registered?(subscriptions[3])
    refute Status.registered?(nil)
    assert Status.paid_online?(subscriptions[0])
    refute Status.paid_online?(subscriptions[3]), "online but not paid"
    refute Status.paid_online?(subscriptions[2]), "paid by cheque"
  end

  def test_a_partner_has_the_days_and_the_options_they_chose
    s = subscriptions[1]
    assert Status.partner_has_group?(s, 2, groups:, holder:), "a day"
    assert Status.partner_has_group?(s, 1, groups:, holder:), "the conference"
    assert Status.partner_has_group?(s, 22, groups:, holder:), "an option they chose"
    refute Status.partner_has_group?(s, 21, groups:, holder:), "the member's option"
    refute Status.partner_has_group?(subscriptions[0], 2, groups:, holder:), "no partner"
  end

  # As before, a partner "has" any group that isn't a day option, even one
  # outside the conference, such as a branch.
  def test_a_partner_has_groups_outside_the_conference
    assert Status.partner_has_group?(subscriptions[1], 99, groups:, holder:)
  end

  # "Couple" with a capital isn't a couple, as before: the old code compared
  # the exact text.
  def test_couple_is_the_exact_text
    refute Status.couple?(subscriptions[5])
  end
end
