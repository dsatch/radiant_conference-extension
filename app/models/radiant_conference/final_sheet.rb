module RadiantConference
  # A conference's registrations as they stand when it's finished, as a
  # spreadsheet: a row for each person, so two for a couple. It becomes the
  # only record once the registrations are cleared, so it has more than the
  # registrar's downloads: years, registration numbers, what was owed, those
  # who haven't paid, the partner's own choices, and registrations whose
  # reader's account has gone. A second sheet has anyone in the
  # conference's groups who isn't registered.
  class FinalSheet
    COLUMNS = %w[registration name partner_of email phone address first_registered payment_method paid_on owed paid registered_for full notes
                 keep_private first_conference flight pickups].freeze
    NAME = 160

    attr_reader :conference

    def initialize(conference, now: Time.current)
      @conference, @now = conference, now
    end

    def registrations = @registrations ||= Registration.where(conference_group_id: conference.id).order(:id).includes(:reader).each { _1.conference = conference }.to_a
    def memberships = @memberships ||= RadiantReader::Membership.where(group_id: conference.groups.map(&:id)).order(:id).includes(:reader).to_a
    def empty? = registrations.empty? && memberships.empty?
    def people = registrations.sum { _1.couple? ? 2 : 1 }

    # To tell whether anyone's registered, paid or changed since.
    def mark = [registrations.map { [_1.id, _1.updated_at, _1.paid_at, _1.group_ids, _1.partner_group_ids] }, memberships.map { [_1.reader_id, _1.group_id] }.sort_by(&:hash)]

    def sheets
      @sheets ||= { "Registrations" => [[title], headings, *registrations.flat_map { rows(_1) }],
                    **(others.any? ? { "Not registered" => [[t("others_title")], [number_heading, *%w[name email phone groups].map { t("columns.#{_1}") }], *others] } : {}) }
    end

    def bytes = @bytes ||= SheetFile.write(sheets)
    def title = t("title", year:, name: conference.name.first(NAME))
    def filename = "#{title.parameterize.first(100)}.xls"
    def caption = t("caption", count: people, date: I18n.l(@now.to_date, format: "%-d %B %Y"))

    # When it was held, or as near as can be told.
    def year
      held = Settings.date(conference.homepage&.field("conference_starts")&.content)&.year
      held || conference.name[/\b20\d\d\b/] || registrations.first&.created_at&.year || @now.year
    end

    private

    def t(key, **) = I18n.t("conference_extension.finish.sheet.#{key}", **)
    def number_heading = RadiantMembershipManager.organisation.member_number_column.to_s.humanize
    def headings = [number_heading, *COLUMNS.map { t("columns.#{_1}") }]
    def day(time) = time&.strftime("%Y-%m-%d")

    def rows(registration)
      reader = registration.reader && Registrant.new(registration.reader, registration)
      name = registration.member_name.presence || reader&.name || t("gone")
      shared = { "registration" => registration.id, "email" => reader&.email, "phone" => reader&.phone, "address" => reader&.postal_address_string.to_s,
                 "first_registered" => day(registration.created_at), "payment_method" => registration.payment_method, "paid_on" => day(registration.paid_at) || t("unpaid"),
                 "full" => yes_no(registration.has_group?(conference.id)), "notes" => registration.notes, "keep_private" => yes_no(registration.do_not_publish_contact_details),
                 "first_conference" => yes_no(registration.first_conference), "flight" => registration.pickup_from_incoming_flight, "pickups" => registration.pickups_from_to_conference }
      member = shared.merge("name" => name, "owed" => registration.levy, "paid" => registration.paid_amount, "registered_for" => names(registration.registered_for_groups))
      # The amounts are the member's row's, so the columns add up.
      partner = shared.merge("name" => registration.partner_name, "partner_of" => name, "registered_for" => names(registration.partner_registered_for_groups)) if registration.couple?
      [member, partner].compact.map { |row| [reader&.member_number, *COLUMNS.map { row[_1] }] }
    end

    def names(groups) = groups.map(&:name).join(", ")
    def yes_no(value) = value ? I18n.t("yes") : I18n.t("no")

    def others
      @others ||= memberships.group_by(&:reader).except(nil, *registrations.map(&:reader)).map do |reader, theirs|
        names = conference.groups.select { |group| theirs.any? { _1.group_id == group.id } }.map(&:name)
        [reader.member_number, reader.name, reader.email, reader.phone, names.join(", ")]
      end
    end
  end
end
