module RadiantConference
  # Who is going to what, read from the registrations themselves rather
  # than from reader group membership, as Dean decided on 16 December 2026.
  #
  # A couple's partner isn't a reader, so their day options are joined by
  # the member, and a group can't say whose option it is. The old pages
  # started from a group's readers: the registrar's list and count for a
  # group (Conference::BranchAdminExtension#index_with_conference_hook),
  # and the receipt, which listed every option the member's reader was in
  # as "Your choice", the partner's included. Here each registration says
  # whether the member, the partner, or both are in a group, and the
  # receipt lists each person's choices.
  #
  # Groups are still joined when a registration is paid, for messages and
  # access; nothing here reads them.
  module RegistrationLists
    S = RegistrationStatus

    # Who in a paid registration is in a group: [member?, partner?]. The
    # member is in the groups they chose. The partner is in the options
    # they chose, and in the conference and the days with the member.
    def self.attending(subscription, group, groups:, holder:)
      return [false, false] unless S.paid?(subscription) && S.conference_group?(group, holder)

      member = S.has_group?(subscription, group.id)
      partner = S.couple?(subscription) &&
                (S.day_option?(group, holder) ? subscription.partner_group_ids.to_a.map(&:to_i).include?(group.id) : member)
      [member, partner]
    end

    # The readers to list for a group: those whose paid registration has
    # the member or the partner in it, in the order given.
    def self.readers_in(readers, group, groups:, holder:)
      readers.select do |r|
        r.conference_subscription && attending(r.conference_subscription, group, groups:, holder:).any?
      end
    end

    # The group's count: everyone in it, members and partners.
    def self.count(readers, group, groups:, holder:)
      readers.sum do |r|
        next 0 unless r.conference_subscription

        attending(r.conference_subscription, group, groups:, holder:).count(true)
      end
    end

    # The receipt's choices: for the conference and each day the member
    # registered for, in position order, the options the member chose and
    # the options the partner chose (none for a single registration).
    Choice = Data.define(:group, :member_options, :partner_options)

    def self.receipt_choices(subscription, groups:, holder:)
      heads = []
      heads << holder if S.has_group?(subscription, holder.id)
      heads += S.day_groups(subscription, groups:, holder:)
      member = S.day_option_groups(subscription, groups:, holder:)
      partner = S.couple?(subscription) ? S.partner_day_option_groups(subscription, groups:) : []
      heads.map do |head|
        Choice.new(group: head, member_options: options_of(head, member, subscription.group_ids, groups),
                   partner_options: options_of(head, partner, subscription.partner_group_ids, groups))
      end
    end

    def self.options_of(head, chosen, ids, groups)
      Extras.after_options(chosen.select { S.parent_id(_1) == head.id }, ids, groups:)
    end
    private_class_method :options_of
  end
end
