$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "radiant_conference/rules"
require "minitest/autorun"

# Stand-ins for the reader extension's Group and the conference's
# ConferenceSubscription, with just what the pricing rules use.
module ConferenceFixtures
  FakeGroup = Struct.new(:id, :conference_price, :day_registration_fee, :extra_levy, :conference, keyword_init: true) do
    def is_conference_group? = conference != false
  end

  class FakeGroups
    attr_reader :conference_groups_holder

    def initialize(groups, holder_id)
      @groups = groups.to_h { |group| [group.id, group] }
      @conference_groups_holder = @groups.fetch(holder_id)
    end

    # Like ActiveRecord's find: one id, or an array of ids.
    def find(ids)
      ids.is_a?(Array) ? ids.map { |id| find(id) } : @groups.fetch(ids.to_i)
    end
  end

  FakeSubscription = Struct.new(:group_ids, :partner_group_ids, :single_or_couple, :levy, :saved, keyword_init: true) do
    def couple? = single_or_couple == "couple"
    def save = self.saved = true
  end

  # Group 1 is the conference ("full conference"), 2-4 its days, 31-42 the
  # days' options. 99 is an ordinary group.
  def groups(full_price: 450, day_registration_fee: 25)
    FakeGroups.new([
      FakeGroup.new(id: 1, conference_price: full_price, day_registration_fee:),
      FakeGroup.new(id: 2, conference_price: 120),
      FakeGroup.new(id: 3, conference_price: 150),
      FakeGroup.new(id: 31, conference_price: 0),
      FakeGroup.new(id: 32, conference_price: 30, extra_levy: 20),
      FakeGroup.new(id: 4, conference_price: 160, extra_levy: 15),
      FakeGroup.new(id: 41, conference_price: 60, extra_levy: 45),
      FakeGroup.new(id: 42, conference_price: 10),
      FakeGroup.new(id: 99, conference_price: 1000, conference: false)
    ], 1)
  end

  def subscription(group_ids, couple: false)
    FakeSubscription.new(group_ids:, partner_group_ids: [], single_or_couple: couple ? "couple" : "single")
  end

  def price(subscription, params = {}, **group_options)
    RadiantConference::CalculatesConferenceLevy
      .update_subscription_levy_and_group_ids_from_params(subscription, params, groups: groups(**group_options))
    subscription
  end
end
