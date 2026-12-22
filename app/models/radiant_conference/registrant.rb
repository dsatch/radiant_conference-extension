module RadiantConference
  # A reader with their registration, as the registrar's pages and
  # downloads ask for them.
  class Registrant < SimpleDelegator
    attr_reader :conference_subscription

    def initialize(reader, registration)
      super(reader)
      @conference_subscription = registration
    end

    # The downloads' name for the member number.
    def nzffa_membership_id = membership_id
    def name = super.presence || [forename, surname].compact_blank.join(" ")

    def postal_address_array = [post_line1, post_line2, "#{post_city} #{postcode}", post_province, post_country].select(&:present?)
    def postal_address_string = postal_address_array.join("\n")

    # Whether they're down for the full conference, from what they chose.
    def groups
      conference = conference_subscription&.conference
      conference && conference_subscription.has_group?(conference.id) ? [conference.holder] : []
    end
  end
end
