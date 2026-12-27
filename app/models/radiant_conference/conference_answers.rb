module RadiantConference
  # A conference as the guided setup's answers (Guide): what the site has
  # now, to change it, or last year's, to start the next one from.
  class ConferenceAnswers
    # Nothing yet but what the settings say, which a new conference shares.
    def self.blank
      { "name" => "", "description" => "", "starts" => "", "ends" => "", "venue" => "", "days" => [], "booking" => nil, "full" => {}, "fee" => "",
        "registrars" => [], "day_pages" => "no", "registrar_page" => "yes", "home" => "make", "path" => "", "publish" => "no", **settings }
    end

    def self.settings
      own = %w[receipt_name receipt_postal_address receipt_tax_number].to_h { [_1, ::Radiant::Config["conference.#{_1}"].to_s.gsub("\r\n", "\n")] }
      { "early_bird" => Settings.early_until ? "yes" : "no", "early_until" => Settings.early_until&.iso8601.to_s,
        "non_members" => Settings.on?(Settings::NON_MEMBERS) ? "yes" : "no", "flight" => Settings.ask_for_flight? ? "yes" : "no",
        "own_receipt" => own.values.any?(&:present?) ? "yes" : "no", **own }
    end

    # A day's name from its date: "Friday 12 March".
    def self.day_name(starts, number)
      first = Settings.date(starts)
      I18n.l(first + number, format: "%A %-d %B") if first && number
    end

    def initialize(conference) = @conference = conference

    def to_h
      top = @conference.holder
      by_day = Settings.book_by_day? || @conference.id != Conference.current&.id
      { **ConferenceAnswers.blank, "name" => top.name, "description" => words(top), **fields, "full" => prices(top), "fee" => top.day_registration_fee.to_s,
        "booking" => !by_day ? "full" : top.conference_price.to_i.positive? ? "both" : "days",
        "registrars" => registrars.map { Guide.reader_line(_1) }, "home" => (@conference.homepage ? "there" : "make"), "registrar_page" => "no",
        "days" => @conference.children(top).map { day(_1, by_day) } }
    end

    # For the next one: no ids, no dates, and a day that was named after
    # its date will be again.
    def copied
      was = to_h
      days = was["days"].each_with_index.map do |day, i|
        auto = (0..60).find { ConferenceAnswers.day_name(was["starts"], _1) == day["name"] }
        new = day.except("id").merge("key" => "c#{i}", "options" => day["options"].map { |option| option.except("id") })
        auto ? new.merge("auto" => auto) : new
      end
      was.merge("name" => was["name"].sub(/\b20\d\d\b/) { _1.to_i + 1 }, "starts" => "", "ends" => "", "early_until" => "", "home" => "make", "registrar_page" => "yes", "days" => days)
    end

    private

    def plain(group) = GroupNames.plain(group.name, conference: @conference.name)

    def words(group) = group.description.to_s.gsub("\r\n", "\n").strip

    def fields
      page = @conference.homepage
      %w[starts ends venue].to_h { |name| [name, page&.field("conference_#{name}")&.content.to_s] }
    end

    def registrars
      ids = RegistrationFlow.registrar_ids(@conference.homepage&.field("registrar_access_reader_ids")&.content)
      RadiantReader::Reader.where(id: ids).index_by(&:id).values_at(*ids).compact
    end

    def day(group, by_day)
      options = @conference.children(group)
      attending = options.find { @conference.children(_1).any? }
      levied = group.extra_levy.to_i.positive?
      items = attending ? @conference.children(attending) : options
      { "key" => "g#{group.id}", "id" => group.id, "name" => plain(group), "description" => words(group), **prices(group),
        **included(levied || attending.nil? ? group : attending, group), "levied" => levied,
        "kind" => attending ? "any" : options.any? ? "one" : "none", "optout" => "no", "attending" => attending&.id,
        "options" => items.map { |item| option(item, by_day) } }
    end

    # Where only the full conference can be booked, what an option costs is
    # what it adds to it.
    def option(group, by_day)
      costs = by_day ? { "price" => group.conference_price.to_s, **included(group) } : { "price" => group.extra_levy.to_s, "included" => "no", "part" => "" }
      { "id" => group.id, "name" => plain(group), "description" => words(group), **costs }
    end

    def prices(group)
      { "price" => group.conference_price.to_s, "early" => group.early_bird_price.to_s, "outside" => group.non_member_price.to_s,
        "outside_early" => group.non_member_early_bird_price.to_s }
    end

    # Whether the full conference covers it: all, none, or part, with what's
    # still to pay.
    def included(group, priced = group)
      extra = group.extra_levy.to_i
      return { "included" => "yes", "part" => "" } if extra.zero?

      extra == priced.conference_price.to_i ? { "included" => "no", "part" => "" } : { "included" => "part", "part" => extra.to_s }
    end
  end
end
