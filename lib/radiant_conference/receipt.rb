module RadiantConference
  # The conference receipt, ported from conference_subscriptions/receipt.html.erb.
  # It gives what the receipt says, in order, for the view to lay out.
  #
  # The old receipt had NZFFA's name, address, contact details and GST
  # number written in. Here they come from the conference's receipt
  # settings, each falling back to the organisation's own (the membership
  # manager's settings, passed in as `organisation`), so a conference run
  # under another name or tax number can say so. NZFFA's conferences have
  # been run by different branches, so the GST number can vary from one
  # conference to the next: the old receipt's (76-367-043) isn't the
  # membership invoice's (13-843-503). NZFFA's business details are to be
  # confirmed with them at the upgrade. The title and the total's label,
  # which named GST, are settings too.
  #
  # The choices come from the registration (RegistrationLists), as decided
  # on 16 December 2026: under the conference and each day, the member's
  # options as "Your choice:" and the partner's as "Your partner's
  # choice:". The old receipt listed every option in the reader's groups
  # as "Your choice:", the partner's included.
  #
  # With no tax number, it's an "Invoice", not a "Tax invoice" (Dean, 23
  # December 2026). The rest is unchanged. A receipt is for a paid registration: the old
  # one stopped with an error for an unpaid one, so `available?` says
  # whether to show it.
  module Receipt
    # Setting key, default, and the organisation's method it falls back
    # to when blank.
    SETTINGS = [
      ["conference.receipt_title", "Conference registration receipt", nil],
      ["conference.receipt_total_label", "Total:", nil],
      ["conference.receipt_name", nil, :name],
      ["conference.receipt_postal_address", nil, :postal_address_lines],
      ["conference.receipt_phone", nil, :phone],
      ["conference.receipt_fax", nil, :fax],
      ["conference.receipt_email", nil, :contact_email],
      ["conference.receipt_website", nil, :website],
      ["conference.receipt_tax_label", nil, :tax_label],
      ["conference.receipt_tax_number", nil, :tax_number],
      ["conference.receipt_logo_url", nil, :logo_url],
      ["conference.receipt_label_hotel", nil, nil],
      ["conference.receipt_label_flight_pickup", nil, nil]
    ].freeze

    # What NZFFA's old receipt said. The address is NZFFA's current one;
    # the GST number is the last conference's, to be confirmed for the
    # next.
    NZFFA_SETTINGS = {
      "conference.receipt_title" => "Conference subscription acknowledgement / Tax Invoice",
      "conference.receipt_total_label" => "GST Inclusive Total:",
      "conference.receipt_name" => "New Zealand Farm Forestry Association (Inc)",
      "conference.receipt_postal_address" => "National Office\nPO Box 10349\nThe Terrace\nWellington 6143\nNew Zealand",
      "conference.receipt_phone" => "+64 4 472 0432",
      "conference.receipt_fax" => "+64 4 473 6904",
      "conference.receipt_email" => "admin@nzffa.org.nz",
      "conference.receipt_website" => "www.nzffa.org.nz",
      "conference.receipt_tax_label" => "GST#",
      "conference.receipt_tax_number" => "76-367-043"
    }.freeze

    Issuer = Data.define(:name, :postal_address_lines, :phone, :fax, :email, :website, :tax_label, :tax_number, :logo_url)
    Choice = Data.define(:label, :name)
    Head = Data.define(:name, :choices)
    Content = Data.define(:title, :issuer, :check_details, :member_name, :address_lines, :heads, :total_label, :total,
                          :invoice_number, :tax_line, :paid_on, :extras, :notes_heading, :notes)

    CHECK_DETAILS = "Please check your details and advise if there are any errors to the Registrar's email."

    def self.available?(subscription) = RegistrationStatus.paid?(subscription)

    # settings: the conference's settings, by key; blank ones fall back.
    def self.issuer(settings, organisation)
      value = ->(key, method) { present(settings[key]) || (method && present(organisation.public_send(method))) }
      address = value.("conference.receipt_postal_address", nil)
      Issuer.new(name: value.("conference.receipt_name", :name),
                 postal_address_lines: address ? lines(address) : organisation.postal_address_lines.to_a,
                 phone: value.("conference.receipt_phone", :phone), fax: value.("conference.receipt_fax", :fax),
                 email: value.("conference.receipt_email", :contact_email), website: value.("conference.receipt_website", :website),
                 tax_label: value.("conference.receipt_tax_label", :tax_label),
                 tax_number: value.("conference.receipt_tax_number", :tax_number),
                 logo_url: value.("conference.receipt_logo_url", :logo_url))
    end

    # The receipt for a paid registration. reader: forename, surname and
    # postal_address_array. member_id: the reader's membership number.
    # name: how a group's name is shown (the old receipt ran it through
    # Radius, to respect <r:hide/>).
    def self.build(subscription, reader:, member_id:, settings:, organisation:, groups:, holder:, name: ->(g) { g.name })
      raise ArgumentError, "a receipt is for a paid registration" unless available?(subscription)

      issuer = issuer(settings, organisation)
      setting = ->(key) { present(settings[key]) || SETTINGS.assoc(key)[1] }
      Content.new(
        title: setting.("conference.receipt_title"), issuer:, check_details: CHECK_DETAILS,
        member_name: "#{reader.forename} #{reader.surname}", address_lines: reader.postal_address_array.to_a,
        heads: heads(subscription, groups:, holder:, name:),
        total_label: setting.("conference.receipt_total_label"), total: money(subscription.paid_amount),
        invoice_number: "#{issuer.tax_number ? "Tax invoice" : "Invoice"} C#{subscription.created_at.strftime("%Y")}-#{member_id}",
        tax_line: issuer.tax_number && [issuer.tax_label, issuer.tax_number].compact.join(" "),
        paid_on: "Paid at #{subscription.paid_at.strftime("%d %b %Y")}",
        extras: extras(subscription, settings), notes_heading: "Dietary requirements and next of kin:", notes: subscription.notes
      )
    end

    def self.heads(subscription, groups:, holder:, name:)
      RegistrationLists.receipt_choices(subscription, groups:, holder:).map do |c|
        Head.new(name: name.(c.group),
                 choices: c.member_options.map { Choice.new(label: "Your choice:", name: name.(_1)) } +
                          c.partner_options.map { Choice.new(label: "Your partner's choice:", name: name.(_1)) })
      end
    end

    # The lines under the total, as before: each shown if it's set at all,
    # so a blank hotel or flight answer still shows its label.
    def self.extras(subscription, settings)
      [("This is your first conference." if subscription.first_conference),
       ("#{settings["conference.receipt_label_hotel"]} #{subscription.pickups_from_to_conference}" if subscription.pickups_from_to_conference),
       ("#{settings["conference.receipt_label_flight_pickup"]} #{subscription.pickup_from_incoming_flight}" if subscription.pickup_from_incoming_flight),
       ("You DO NOT want your contact details printed in the conference proceedings" if subscription.do_not_publish_contact_details)].compact
    end

    # As number_to_currency: "$1,250.00", and nothing for no amount.
    def self.money(amount)
      return nil if amount.nil?

      units, cents = format("%.2f", amount.to_f.abs).split(".")
      "$#{"-" if amount.to_f.negative?}#{units.reverse.scan(/\d{1,3}/).join(",").reverse}.#{cents}"
    end

    def self.present(value) = (value.respond_to?(:strip) ? (value.strip.empty? ? nil : value) : value)
    def self.lines(text) = text.to_s.lines.map(&:strip).reject(&:empty?)
    private_class_method :heads, :extras, :present, :lines
  end
end
