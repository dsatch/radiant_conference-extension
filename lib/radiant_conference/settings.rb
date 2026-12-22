module RadiantConference
  # The conference's settings, on the reader extension's settings page.
  module Settings
    ROOT = "conference.root_group_id"
    FLIGHT = "conference.ask_flight_info_for_pickup"

    # A conference is a tree of its own: its days are found right below it.
    TOP_GROUPS = -> { RadiantReader::Group.where(ancestry: nil).map { |group| [group.name, group.id.to_s] } }

    DEFAULTS = {
      "conference.receipt_label_flight_pickup" => "Your arrival time and flight, for pickup from the airport:",
      "conference.receipt_label_hotel" => "You will be staying at:"
    }.freeze

    DEFINITIONS = {
      ROOT => { select_from: TOP_GROUPS, allow_blank: true },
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
    end

    def [](key) = ::Radiant::Config[key].presence
    def ask_for_flight? = ![nil, false, "false"].include?(self[FLIGHT])
    def receipt = Receipt::SETTINGS.to_h { |key, *| [key, self[key]] }
  end
end
