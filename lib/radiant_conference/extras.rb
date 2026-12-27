module RadiantConference
  # What can be ticked below a day's option, any number at a time: a day
  # with "Attending" and "Not attending", say, and three meetings below
  # "Attending". They count only for someone who chose the option they're
  # below, and a partner chooses their own (28 December 2026): the old
  # form had one box for both, charged them both for it, and left what was
  # ticked off the receipt and the registrar's lists.
  module Extras
    S = RegistrationStatus

    module_function

    # Below an option: the conference, a day and an option are above it.
    def extra?(group) = S.ancestor_ids(group).size >= 3
    def option_id(group) = S.ancestor_ids(group)[2]

    # The ticked ones that count, given the options that person chose.
    def chosen(ids, options:, groups:)
      ids = ids.map(&:to_i)
      groups.select { extra?(_1) && ids.include?(_1.id) && options.include?(option_id(_1)) }.map(&:id)
    end

    # Adds them to a registration the levy rules have priced: each at its
    # price, or, with the full conference, at its extra levy.
    def add(subscription, member:, partner:, groups:)
      return if member.empty? && partner.empty?

      holder = groups.conference_groups_holder
      full = subscription.group_ids.map(&:to_i).include?(holder.id) && holder.conference_price.to_i.positive?
      subscription.levy += (member + partner).sum { |id| groups.find(id).then { full ? _1.extra_levy : _1.conference_price }.to_i }
      subscription.group_ids += member
      subscription.partner_group_ids += partner
    end

    # Groups, each option followed by what was ticked below it.
    def after_options(listed, ids, groups:)
      ids = ids.to_a.map(&:to_i)
      listed.flat_map do |group|
        below = S.ancestor_ids(group).size == 2 ? groups.select { extra?(_1) && option_id(_1) == group.id && ids.include?(_1.id) } : []
        [group, *below.sort_by { [_1.position.to_i, _1.id] }]
      end
    end
  end
end
