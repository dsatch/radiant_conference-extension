require "date"

module RadiantConference
  # The conference registration downloads, moved unchanged from
  # ConferenceSubscriptionsController#index (all registrations, as XLS and
  # CSV) and Conference::BranchAdminExtension (one conference group's
  # registrations, as CSV and XLS), so they can be tested on their own.
  #
  # Each method gives the rows and file name for a download. Writing them
  # as a spreadsheet or CSV file is left to the port. The conference group
  # (Group.conference_groups_holder) is passed in as `holder`, and the
  # group, readers, count and current time as arguments.
  #
  # Four fixes to the old downloads, as decided on 13 December 2026:
  # - A couple's partner row leaves the amount paid blank in the CSV
  #   downloads too, as the XLS downloads did, so the column adds up.
  # - In the group XLS, a partner's "registered for" lists the partner's
  #   days and options, as the other downloads did, not the member's.
  # - The group CSV's file name ends in .csv; the old header put ".csv"
  #   outside the quoted name.
  # - An online payment still shows its registration number ("online (5)"),
  #   but without changing the subscription's own payment method in
  #   memory, as the old code's concat did.
  # - The member number's heading is number_column, from what the
  #   organisation calls it, not "nzffa_membership_id" (27 December 2026).
  # Everything else is unchanged, and a test checks it against the old code.
  module RegistrationExports
    # The bits of ActiveSupport the old code used.
    module Support
      refine Object do
        def try(method, *args) = send(method, *args)
        def blank? = respond_to?(:empty?) ? (respond_to?(:strip) ? strip.empty? : empty?) : !self
      end
      refine NilClass do
        def try(*) = nil
        def blank? = true
      end
    end
    using Support

    # The readers to list: those with a registration (the old index
    # actions' select).
    def self.registered(readers)
      readers.select{|r| r.conference_subscription }
    end

    # The old index count: one per registration, two for a couple.
    def self.count(readers)
      readers.map{|r| r.conference_subscription.couple? ? 2 : 1}.sum
    end

    # The old index_with_conference_hook count for one group: two if both
    # the member and partner have the group, otherwise one.
    def self.group_count(readers, group)
      readers.map{|r|
        if r.conference_subscription.has_group?(group.id) && r.conference_subscription.partner_has_group?(group.id)
          2
        else
          1
        end}.sum
    end

    # ConferenceSubscriptionsController#index, format.xls.
    def self.all_xls(readers, number_column: "member_id", holder:, count:, now: Time.now)
      rows = []
      columns = %w(nzffa_membership_id name email phone postal_address post_city payment_method date_paid levy notes do_not_publish_contact_details first_conference pickup_from_incoming_flight pickups_from_to_conference registered_for full_registration)
      rows[0] = ["All conference subscriptions (#{count}) - downloaded #{now.strftime("%Y-%m-%d")}"]
      rows[1] = [number_column, *columns.drop(1)].map{|k| k.capitalize}
      next_row_index = 2

      readers.each_with_index do |reader, i|
        rows[next_row_index] = columns.map { |k|
          case k
          when 'notes', 'do_not_publish_contact_details', 'first_conference', 'pickup_from_incoming_flight', 'pickups_from_to_conference' then reader.conference_subscription.try(:send, k).to_s
          when 'payment_method' then
            payment_method = reader.conference_subscription.payment_method
            payment_method = "#{payment_method} (#{reader.conference_subscription.id})" if payment_method == 'online'
            payment_method
          when 'levy' then reader.conference_subscription.try(:paid_amount)
          when 'date_paid' then reader.conference_subscription.try(:paid_at).try(:strftime, "%b %d")
          when 'postal_address' then reader.postal_address_string
          when 'registered_for' then reader.conference_subscription.registered_for_groups.map{|g| g.name}.join(", ")
          when 'full_registration' then
            reader.groups.include?(holder) ? "Full" : "Partial"
          when 'day_options' then
            reader.conference_subscription.day_option_groups.join(', ')
          when 'name' then
            reader.conference_subscription.member_name.blank? ? reader.name : reader.conference_subscription.member_name
          else
            reader.send(k)
          end
        }
        next_row_index += 1
        if reader.conference_subscription.couple?
          # Add partner row
          rows[next_row_index] = columns.map { |k|
            case k
            when 'notes', 'do_not_publish_contact_details', 'first_conference', 'pickup_from_incoming_flight', 'pickups_from_to_conference' then reader.conference_subscription.try(:send, k).to_s
            when 'payment_method'
              payment_method = reader.conference_subscription.payment_method
              payment_method = "#{payment_method} (#{reader.conference_subscription.id})" if payment_method == 'online'
              payment_method
            when 'levy' then ""
            when 'date_paid' then reader.conference_subscription.try(:paid_at).try(:strftime, "%b %d")
            when 'postal_address' then reader.postal_address_string
            when 'registered_for' then reader.conference_subscription.partner_registered_for_groups.map{|g| g.name}.join(", ")
            when 'full_registration' then
              reader.groups.include?(holder) ? "Full" : "Partial"
            when 'name'
              reader.conference_subscription.partner_name
            else
              reader.send(k)
            end
          }
          next_row_index += 1
        end
      end

      filename = "All conference subscriptions (#{count})-#{now.strftime("%Y-%m-%d")}.xls"
      { rows: rows, filename: filename }
    end

    # ConferenceSubscriptionsController#index, format.csv.
    def self.all_csv(readers, number_column: "member_id", holder:, count:, now: DateTime.now)
      csv = []
      csv << [number_column, *%w[name email phone postal_address post_city paid_by date_paid levy notes do_not_publish_contact_details first_conference pickup_from_incoming_flight pickups_from_to_conference registered_for full_registration]]
      readers.each do |r|
        name = r.conference_subscription.member_name.blank? ? r.name : r.conference_subscription.member_name
        csv << [r.nzffa_membership_id, name, r.email, r.phone, r.postal_address_string, r.post_city, r.conference_subscription.try(:payment_method), r.conference_subscription.try(:paid_at).try(:strftime, "%b %d"), r.conference_subscription.try(:paid_amount), r.conference_subscription.try(:notes), r.conference_subscription.try(:do_not_publish_contact_details), r.conference_subscription.try(:first_conference), r.conference_subscription.try(:pickup_from_incoming_flight), r.conference_subscription.try(:pickups_from_to_conference), r.conference_subscription.try(:registered_for_groups).to_a.map{|g| g.name }.join(", "), r.groups.include?(holder) ? "Full" : "Partial"]

        if r.conference_subscription.couple?
          # Add row for partner;
          csv << [r.nzffa_membership_id, r.conference_subscription.partner_name, r.email, r.phone, r.postal_address_string, r.post_city, r.conference_subscription.try(:payment_method), r.conference_subscription.try(:paid_at).try(:strftime, "%b %d"), "", "", r.conference_subscription.try(:do_not_publish_contact_details), r.conference_subscription.try(:first_conference), r.conference_subscription.try(:pickup_from_incoming_flight), r.conference_subscription.try(:pickups_from_to_conference), r.conference_subscription.try(:partner_registered_for_groups).to_a.map{|g| g.name }.join(", "), r.groups.include?(holder) ? "Full" : "Partial" ]
        end
      end
      { rows: csv, filename: "All conference subscriptions (#{count})-#{now.to_s}.csv" }
    end

    # Conference::BranchAdminExtension#render_csv_of_readers_with_conference_hook.
    # The old file name used the action name, which was always "index".
    def self.group_csv(readers, number_column: "member_id", group:, holder:, now: DateTime.now, action_name: "index")
      csv = []
      csv << [number_column, *%w[name email phone postal_address post_city paid_by date_paid levy notes do_not_publish_contact_details first_conference pickup_from_incoming_flight pickups_from_to_conference registered_for full_registration]]
      readers.each do |r|
        next unless r.conference_subscription
        if r.conference_subscription.has_group?(group.id)
          name = r.conference_subscription.member_name.blank? ? r.name : r.conference_subscription.member_name
          payment_method = r.conference_subscription.payment_method
          payment_method = "#{payment_method} (#{r.conference_subscription.id})" if payment_method == 'online'
          csv << [r.nzffa_membership_id, name, r.email, r.phone, r.postal_address_string, r.post_city, payment_method, r.conference_subscription.try(:paid_at).try(:strftime, "%b %d"), r.conference_subscription.try(:paid_amount), r.conference_subscription.try(:notes), r.conference_subscription.try(:do_not_publish_contact_details), r.conference_subscription.try(:first_conference), r.conference_subscription.try(:pickup_from_incoming_flight), r.conference_subscription.try(:pickups_from_to_conference), r.conference_subscription.try(:registered_for_groups).map{|g| g.name }.join(", "), r.groups.include?(holder) ? "Full" : "Partial" ]
        end
        if r.conference_subscription.couple? && r.conference_subscription.partner_has_group?(group.id)
          # Add row for partner;
          payment_method = r.conference_subscription.payment_method
          payment_method = "#{payment_method} (#{r.conference_subscription.id})" if payment_method == 'online'
          csv << [r.nzffa_membership_id, r.conference_subscription.partner_name, r.email, r.phone, r.postal_address_string, r.post_city, payment_method, r.conference_subscription.try(:paid_at).try(:strftime, "%b %d"), "", "", r.conference_subscription.try(:do_not_publish_contact_details), r.conference_subscription.try(:first_conference), r.conference_subscription.try(:pickup_from_incoming_flight), r.conference_subscription.try(:pickups_from_to_conference), r.conference_subscription.try(:partner_registered_for_groups).to_a.map{|g| g.name }.join(", "), r.groups.include?(holder) ? "Full" : "Partial" ]
        end
      end
      { rows: csv, filename: "#{group.name}_#{action_name}_#{now.to_s}.csv" }
    end

    # Conference::BranchAdminExtension#render_xls_of_readers_with_conference_hook.
    def self.group_xls(readers, number_column: "member_id", group:, holder:, count:, now: Time.now)
      rows = []
      columns = %w(nzffa_membership_id name email phone postal_address post_city payment_method date_paid levy notes do_not_publish_contact_details first_conference pickup_from_incoming_flight pickups_from_to_conference registered_for full_registration)
      rows[0] = ["#{group.name} subscriptions (#{count}) downloaded #{now.strftime("%Y-%m-%d")}"]
      rows[1] = [number_column, *columns.drop(1)].map{|k| k.capitalize}
      next_row_index = 2
      readers.each do |reader|
        if !reader.conference_subscription.couple? || reader.conference_subscription.group_ids.map(&:to_i).include?(group.id)
          rows[next_row_index] = columns.map { |k|
            case k
            when 'notes', 'do_not_publish_contact_details', 'first_conference', 'pickup_from_incoming_flight', 'pickups_from_to_conference' then reader.conference_subscription.try(:send, k).to_s
            when 'payment_method' then
              payment_method = reader.conference_subscription.payment_method
              payment_method = "#{payment_method} (#{reader.conference_subscription.id})" if payment_method == 'online'
              payment_method
            when 'levy' then reader.conference_subscription.try(:paid_amount)
            when 'date_paid' then reader.conference_subscription.try(:paid_at).try(:strftime, "%b %d")
            when 'postal_address' then reader.postal_address_string
            when 'registered_for' then reader.conference_subscription.try(:registered_for_groups).to_a.map{|g| g.name}.join(", ")
            when 'full_registration' then
              reader.groups.include?(holder) ? "Full" : "Partial"
            when 'name' then
              reader.conference_subscription.member_name.blank? ? reader.name : reader.conference_subscription.member_name
            else
              reader.send(k)
            end
          }
          next_row_index += 1
        end
        if reader.conference_subscription.couple? && reader.conference_subscription.partner_has_group?(group.id)
          # Add partner row
          rows[next_row_index] = columns.map { |k|
            case k
            when 'notes', 'do_not_publish_contact_details', 'first_conference', 'pickup_from_incoming_flight', 'pickups_from_to_conference' then reader.conference_subscription.try(:send, k).to_s
            when 'payment_method' then
              payment_method = reader.conference_subscription.payment_method
              payment_method = "#{payment_method} (#{reader.conference_subscription.id})" if payment_method == 'online'
              payment_method
            when 'levy' then ""
            when 'date_paid' then reader.conference_subscription.try(:paid_at).try(:strftime, "%b %d")
            when 'postal_address' then reader.postal_address_string
            when 'registered_for' then reader.conference_subscription.partner_registered_for_groups.map{|g| g.name}.join(", ")
            when 'full_registration' then
              reader.groups.include?(holder) ? "Full" : "Partial"
            when 'name'
              reader.conference_subscription.partner_name
            else
              reader.send(k)
            end
          }
          next_row_index += 1
        end
      end
      { rows: rows, filename: "#{group.name} (#{count})-#{now.strftime("%Y-%m-%d")}.xls" }
    end
  end
end
