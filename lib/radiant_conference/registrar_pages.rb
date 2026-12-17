module RadiantConference
  # The registrar's pages, ported from conference_subscriptions/index
  # (all registrations), email (the list to paste into BCC), invite
  # (finding a member to register) and branch_admin/index_for_conference
  # (one conference group's registrants). Each gives the rows the page
  # shows, for the view to lay out with its links: each group in
  # registered_for (branch_admin_path), Edit (branch_admin_edit_path),
  # Delete, where `delete` is set, and Receipt. paid_by shows an online
  # payment's registration number on a group's page, as before.
  #
  # As decided on 16 December 2026, who is listed comes from the
  # registrations (RegistrationLists), not from reader groups: all
  # registrations lists each paid registration in the conference or any
  # of its days, and a group's page lists the member and the partner each
  # where they are in it. Readers are passed in with their registration
  # (conference_subscription); finding them is left to the controller.
  #
  # The rest is unchanged, apart from two things: on the all
  # registrations page, a row's Edit link can name the conference group,
  # rather than the first conference group in the reader's groups, which
  # the old page stopped on if there was none; and a member search with
  # nothing to find shows no results, where the old page stopped with an
  # error. The views head the member ID column with the organisation's
  # member ID label, where the old ones said "nzffa id".
  module RegistrarPages
    S = RegistrationStatus
    L = RegistrationLists

    Row = Data.define(:reader, :subscription, :partner, :member_id, :name, :email, :phone_lines, :address_lines,
                      :registered_for, :paid_by, :paid_on, :levy, :notes, :delete)
    Page = Data.define(:heading, :count, :rows)

    # All registrations: the readers whose paid registration is in the
    # conference or a day, by surname, each followed by their partner's
    # row; counted two for a couple.
    def self.all(readers, groups:, holder:, member_id: ->(r) { r.nzffa_membership_id })
      listed = by_surname(registered(readers, groups:, holder:))
      count = listed.sum { S.couple?(_1.conference_subscription) ? 2 : 1 }
      rows = listed.flat_map do |r|
        s = r.conference_subscription
        [row(r, partner: false, groups:, holder:, member_id:, number: false),
         (row(r, partner: true, groups:, holder:, member_id:, number: false) if S.couple?(s))].compact
      end
      Page.new(heading: "All conference registrations (#{count})", count:, rows:)
    end

    # One conference group's registrants: each member and partner in it,
    # by surname.
    def self.group(readers, group, groups:, holder:, member_id: ->(r) { r.nzffa_membership_id })
      count = L.count(readers, group, groups:, holder:)
      rows = by_surname(L.readers_in(readers, group, groups:, holder:)).flat_map do |r|
        member, partner = L.attending(r.conference_subscription, group, groups:, holder:)
        [(row(r, partner: false, groups:, holder:, member_id:, number: true) if member),
         (row(r, partner: true, groups:, holder:, member_id:, number: true) if partner)].compact
      end
      Page.new(heading: "#{group.name} Registrants (#{count})", count:, rows:)
    end

    # The readers on the all registrations page, in the order given: those
    # whose paid registration is in the conference or one of its days.
    def self.registered(readers, groups:, holder:)
      days = groups.select { S.conference_group?(_1, holder) && S.parent_id(_1) == holder.id }
      readers.select do |r|
        s = r.conference_subscription
        s && [holder, *days].any? { |g| L.attending(s, g, groups:, holder:).any? }
      end
    end

    # The email page: the same readers, as "Name" <email>, joined by ", ".
    def self.email_list(readers, groups:, holder:)
      registered(readers, groups:, holder:).map { %("#{_1.name}" <#{_1.email}>) }.join(", ")
    end

    # The registration controller's pages that only registrars may open,
    # by action. The old controller checked only index (all registrations)
    # and destroy; as decided on 17 December 2026, invite (the member
    # search) and email (the BCC list) are added, as anyone signed in
    # could search every reader by name or email and see their member
    # number and address, or see every registrant's name and address.
    # Anyone else is sent to their dashboard with DENIED, as before.
    REGISTRARS_ONLY = %i[index destroy invite email].freeze
    DENIED = "You do not have registrar access"

    def self.allowed?(action, registrar:) = registrar || !REGISTRARS_ONLY.include?(action.to_sym)

    # Where a secretary goes after registering someone on the membership
    # manager's registration page (its next_for_secretary): the member
    # search, to register them for the conference, but only while there's
    # a current conference, its group (`holder`, from the
    # conference.root_group_id setting) having a published homepage, and
    # only if the secretary is one of its registrars, listed in that
    # homepage's registrar_access_reader_ids field. Nil otherwise. As
    # decided on 17 December 2026: the old registration page always went
    # to the search, which failed without a conference, and whose Edit
    # links refuse anyone who isn't a registrar.
    INVITE_PATH = "/conference_subscriptions/invite/"

    def self.invite_path(holder, reader_id:)
      page = holder&.homepage
      return unless page&.published?
      INVITE_PATH if RegistrationFlow.registrar?(reader_id, page.field("registrar_access_reader_ids")&.content)
    end

    # The member search: a member ID to go straight to, and a field to
    # search by, the email if given, otherwise the name, as before; nil
    # where nothing was given. The controller looks the member up, and
    # searches surname or forename, or email, containing the term.
    Search = Data.define(:member_id, :field, :term)

    def self.search(params)
      given = ->(key) { (v = params[key] || params[key.to_s]).to_s.strip.empty? ? nil : v }
      field = (:email if given.(:email)) || (:name if given.(:name))
      Search.new(member_id: given.(:nzffa_id), field:, term: field && given.(field))
    end

    # The search results: by surname, with what each registered for: each
    # day of a paid registration, followed by the options the member and
    # the partner chose for it. The old page listed the reader's groups in
    # the conference, so the partner's options too, in no set order.
    Found = Data.define(:reader, :member_id, :name, :email, :registered_for)

    def self.found(readers, groups:, holder:, member_id: ->(r) { r.nzffa_membership_id })
      return [] if readers.nil?

      by_surname(readers).map do |r|
        Found.new(reader: r, member_id: member_id.(r), name: r.name, email: r.email,
                  registered_for: couple_registered_for(r.conference_subscription, groups:, holder:).map(&:name).join(", "))
      end
    end

    def self.couple_registered_for(s, groups:, holder:)
      return [] unless s && S.paid?(s)

      options = S.day_option_groups(s, groups:, holder:)
      options |= S.partner_day_option_groups(s, groups:) if S.couple?(s)
      S.day_groups(s, groups:, holder:).flat_map do |day|
        [day, *options.select { S.parent_id(_1) == day.id }.sort_by { [_1.position.to_i, _1.id] }]
      end
    end

    def self.row(reader, partner:, groups:, holder:, member_id:, number:)
      s = reader.conference_subscription
      name = if partner then s.partner_name
             elsif s.member_name.to_s.strip.empty? then reader.name
             else s.member_name
             end
      registered = partner ? S.partner_registered_for_groups(s, groups:, holder:) : S.registered_for_groups(s, groups:, holder:)
      Row.new(reader:, subscription: s, partner:, member_id: member_id.(reader), name:, email: reader.email,
              phone_lines: [reader.phone, reader.mobile].reject { _1.to_s.strip.empty? },
              address_lines: reader.postal_address_array.to_a, registered_for: registered,
              paid_by: number && s.payment_method == 'online' ? "online (#{s.id})" : s.payment_method,
              paid_on: s.paid_at&.strftime("%d %B %H:%M"), levy: partner ? nil : Receipt.money(s.paid_amount),
              notes: s.notes, delete: !partner)
    end

    def self.by_surname(readers) = readers.sort_by.with_index { |r, i| [r.surname.to_s, i] }
    private_class_method :row, :by_surname, :couple_registered_for
  end
end
