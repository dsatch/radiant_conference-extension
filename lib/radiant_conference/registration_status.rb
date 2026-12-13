module RadiantConference
  # A registration's status and the conference groups it covers, moved
  # unchanged from ConferenceSubscription, Conference::GroupExtension and
  # Conference::ReaderExtension so they can be tested on their own.
  #
  # Groups are reader's groups: a tree kept with the ancestry gem, where a
  # group's `ancestry` is the ids above it joined by "/" ("1/2"), or nil at
  # the top. Reader always orders groups by `position`. The conference
  # group (Group.conference_groups_holder) is passed in as `holder`, and
  # every group the rules may look at as `groups`.
  #
  # The old code fetched some of these with database queries; they are
  # ported from the queries' conditions:
  #   day_groups         ancestry = "<holder id>"
  #   day_option_groups  ancestry LIKE "<holder id>/%"
  #   children           ancestry ends with the group's own id
  # all among the registration's group ids, in position order. Groups with
  # the same position come out by id here; the database gave no order.
  #
  # Kept as it was: the rules assume the conference group is at the top of
  # the tree. If it had a parent, its days would count as day options and
  # day_groups would find nothing.
  module RegistrationStatus
    # A group's place in the tree.
    def self.ancestor_ids(group) = group.ancestry.to_s.split("/").map(&:to_i)
    def self.parent_id(group) = ancestor_ids(group).last

    # Group#is_conference_group?: the conference group or anything below it.
    def self.conference_group?(group, holder)
      (ancestor_ids(group) << group.id).include?(holder.id)
    end

    # Group#is_conference_day_option?: a conference group whose parent has
    # a parent.
    def self.day_option?(group, holder)
      conference_group?(group, holder) && !parent_id(group).nil? && ancestor_ids(group).size >= 2
    end

    def self.couple?(subscription) = subscription.single_or_couple == 'couple'
    def self.paid?(subscription) = !subscription.paid_at.nil?
    def self.paid_online?(subscription) = paid?(subscription) && subscription.payment_method == 'online'

    # Reader#is_registered_for_conference?: has a registration, and it's paid.
    def self.registered?(subscription) = !subscription.nil? && paid?(subscription)

    def self.has_group?(subscription, id)
      subscription.group_ids.to_a.map(&:to_i).include?(id)
    end

    # The partner has a group if they chose it as an option, or if it isn't
    # a day option at all (the conference itself, or a day).
    def self.partner_has_group?(subscription, id, groups:, holder:)
      couple?(subscription) && (
        subscription.partner_group_ids.to_a.map(&:to_i).include?(id) || !day_option?(find(groups, id), holder)
      )
    end

    def self.day_groups(subscription, groups:, holder:)
      in_order(chosen(groups, subscription.group_ids).select { |g| g.ancestry.to_s == holder.id.to_s && !g.ancestry.nil? })
    end

    def self.day_option_groups(subscription, groups:, holder:)
      in_order(chosen(groups, subscription.group_ids).select { |g| g.ancestry.to_s.start_with?("#{holder.id}/") })
    end

    # Every registration has a partner list: registrations from before
    # partner options were added (27 January 2015) are assumed not to
    # exist, as decided on 13 December 2026.
    def self.partner_day_option_groups(subscription, groups:)
      in_order(chosen(groups, subscription.partner_group_ids))
    end

    # Each day the member chose, followed by the options they chose for it.
    def self.registered_for_groups(subscription, groups:, holder:)
      day_groups(subscription, groups:, holder:).map { |g| [g, children(groups, g, day_option_groups(subscription, groups:, holder:))] }.flatten
    end

    # Each day the member chose, followed by the options the partner chose.
    def self.partner_registered_for_groups(subscription, groups:, holder:)
      day_groups(subscription, groups:, holder:).map { |g| [g, children(groups, g, partner_day_option_groups(subscription, groups:))] }.flatten
    end

    # The group's children that are among the given groups.
    def self.children(groups, parent, among)
      ids = among.map(&:id)
      in_order(groups.select { |g| parent_id(g) == parent.id && ids.include?(g.id) })
    end

    def self.find(groups, id) = groups.find { |g| g.id == id.to_i } || raise(KeyError, "no group #{id}")
    def self.chosen(groups, ids) = (wanted = ids.to_a.map(&:to_i)) && groups.select { |g| wanted.include?(g.id) }
    def self.in_order(groups) = groups.sort_by { |g| [g.position.to_i, g.id] }
    private_class_method :find, :chosen, :in_order, :children
  end
end
