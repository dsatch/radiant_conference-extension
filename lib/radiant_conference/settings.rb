module RadiantConference
  # The conference's settings, on the reader extension's settings page.
  module Settings
    ROOT = "conference.root_group_id"
    FLIGHT = "conference.ask_flight_info_for_pickup"
    # How people book and what they pay (Dean, 28 December 2026).
    OPEN = "conference.registration_open?"
    BY_DAY = "conference.book_by_day?"
    EARLY_UNTIL = "conference.early_bird_until"
    NON_MEMBERS = "conference.non_member_prices?"

    A_DATE = lambda do |setting|
      setting.errors.add(:value, I18n.t("conference_extension.prices.bad_date")) unless Settings.date(setting.value)
    end

    # A conference is a tree of its own: its days are found right below it.
    TOP_GROUPS = -> { RadiantReader::Group.where(ancestry: nil).map { |group| [group.name, group.id.to_s] } }

    DEFAULTS = {
      "conference.receipt_label_flight_pickup" => "Your arrival time and flight, for pickup from the airport:",
      "conference.receipt_label_hotel" => "You will be staying at:"
    }.freeze

    DEFINITIONS = {
      ROOT => { select_from: TOP_GROUPS, allow_blank: true },
      OPEN => { type: :boolean, default: true },
      BY_DAY => { type: :boolean, default: true },
      EARLY_UNTIL => { validate_with: A_DATE, allow_blank: true },
      NON_MEMBERS => { type: :boolean, default: false },
      FLIGHT => { type: :boolean, default: false },
      **Receipt::SETTINGS.to_h { |key, default, _| [key, { default: DEFAULTS[key] || default }.compact] }
    }.freeze

    # Settings of several lines.
    MULTILINE = %w[conference.receipt_postal_address].freeze

    module_function

    def register(definitions = ::Radiant::Config.definitions)
      DEFINITIONS.each do |key, options|
        next if definitions[key] && !definitions[key].empty?

        definitions[key] = ::Radiant::Config::Definition.new(options.merge(definer: "radiant_conference"))
      end
    end

    def defaults = DEFINITIONS.filter_map { |key, options| [key, options[:default].to_s] unless options[:default].nil? }.to_h

    # Stores each default whose setting the site doesn't have.
    def store_defaults(table = RadiantReader::Settings::ConfigRow)
      have = table.where(key: defaults.keys).pluck(:key)
      (defaults.keys - have).each { |key| table.create!(key:, value: defaults[key]) }
      # Radiant's copy of the settings can outlast a restart.
      ::Radiant::Config.initialize_cache
    end

    def [](key) = ::Radiant::Config[key].presence
    def ask_for_flight? = on?(FLIGHT)
    def registration_open? = on?(OPEN)
    def book_by_day? = on?(BY_DAY)

    # A tick box, or its default where the site hasn't got it.
    def on?(key)
      value = ::Radiant::Config[key]
      value.nil? ? DEFINITIONS[key][:default] : value.to_s == "true"
    end

    # A date typed as 2027-03-01, or nil.
    def date(text)
      Date.iso8601(text.to_s.strip) if text.to_s.strip.match?(/\A\d{4}-\d\d-\d\d\z/)
    rescue Date::Error
      nil
    end

    def early_until = date(self[EARLY_UNTIL])
    def early?(on) = !early_until.nil? && on <= early_until

    # Only once there's a members group, or everyone would be a non-member.
    def non_member_prices? = on?(NON_MEMBERS) && !RadiantMembershipManager.organisation.members_group_id.nil?

    # What a registration is priced at: by the day it was begun, so
    # changing it later doesn't lose the early-bird price, and by whether
    # the reader is a member now.
    def rate(registration)
      Rate.new(early: early?((registration.created_at || Time.current).to_date),
               outside: non_member_prices? && !RadiantMembershipManager::RegisteredGroup.member?(registration.reader))
    end

    def receipt = Receipt::SETTINGS.to_h { |key, *| [key, self[key]] }
  end
end
