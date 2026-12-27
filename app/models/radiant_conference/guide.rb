module RadiantConference
  # The conference's guided setup (Readers → Conference; Dean, 28 December
  # 2026): a question at a time, and nothing made or changed until the
  # list at the end is agreed to (create!, in GuideWork). It sets up a new
  # conference, from nothing, from another, or in the groups of the last one
  # once it's finished (Finish), or changes the one there is.
  #
  # It never removes a page, and only takes out groups when reusing the last
  # conference's, for days or choices there won't be. When changing a
  # conference, only
  # what's been changed in the answers is saved, so a change made
  # elsewhere in the meantime isn't undone.
  class Guide
    include GuideWork

    QUESTIONS = %w[about days choices booking prices registrars form pages check].freeze
    KINDS = %w[none one any].freeze
    BOOKINGS = %w[both full days].freeze
    INCLUDED = %w[yes no part].freeze
    # The answers each question's form gives, but for the lists.
    FIELDS = { "about" => %w[name starts ends venue description], "booking" => %w[booking early_bird early_until non_members], "prices" => %w[fee],
               "form" => %w[flight own_receipt receipt_name receipt_postal_address receipt_tax_number],
               "pages" => %w[home path day_pages registrar_page publish] }.freeze
    PRICES = %w[price early outside outside_early].freeze
    NAME = 200
    LONGEST = 31
    MOST = 60

    def initialize = @saved = GuideAnswers.current

    # Begins again: a new one, one from another conference, one in the last
    # one's groups, or changes to the one there is.
    def self.start!(mode, from: nil)
      answers = case mode
                when "change" then ConferenceAnswers.new(from).to_h.then { _1.merge("mode" => "change", "conference" => from.id, "was" => _1, "seen" => QUESTIONS) }
                when "reuse" then ConferenceAnswers.new(from).then { |old| old.reused.merge("mode" => "reuse", "conference" => from.id, "was" => old.to_h, "seen" => []) }
                when "copy" then ConferenceAnswers.new(from).copied.merge("mode" => "new", "from" => from.id, "seen" => [])
                else ConferenceAnswers.blank.merge("mode" => "new", "seen" => [])
                end
      GuideAnswers.transaction do
        GuideAnswers.destroy_all
        GuideAnswers.create!(answers:)
      end
    end

    # Conferences to start from: the current one, and any top group with
    # registrations or a conference price.
    def self.past
      ids = [Settings[Settings::ROOT], *Registration.distinct.pluck(:conference_group_id)].compact.map(&:to_i)
      top = RadiantReader::Group.where(ancestry: nil)
      top.where(id: ids).or(top.where.not(conference_price: nil)).reorder(id: :desc).to_a
    end

    # "Rae Jones (57)", as the registrars' boxes have them.
    def self.reader_line(reader) = "#{reader.name} (#{reader.id})"

    def answers = @saved.answers
    def [](key) = answers[key]
    def started? = @saved.persisted?
    def change? = self["mode"] == "change"
    def reuse? = self["mode"] == "reuse"
    # Its groups are there already.
    def there? = change? || reuse?
    def was = self["was"] || {}
    def conference = @conference ||= there? && Conference.with_id(self["conference"]) || nil
    def forget! = GuideAnswers.destroy_all

    # The conference it changes has been deleted, or isn't the current one.
    # Nor can the last one's groups be reused once there's another current
    # conference, or someone's registered in them.
    def stale?
      return change? && (conference.nil? || conference.id != Conference.current&.id) unless reuse?

      conference.nil? || !Conference.current.nil? || registered.positive?
    end

    def early? = self["early_bird"] == "yes"
    def outside? = self["non_members"] == "yes"
    def by_day? = self["booking"] != "full"
    def full? = self["booking"] != "days"

    # The prices asked for, and so the boxes: an ordinary one, and whichever
    # others are used.
    def price_fields = ["price", *("early" if early?), *("outside" if outside?), *("outside_early" if early? && outside?)]

    def days = @days ||= Array(self["days"]).map { |day| day["auto"] ? day.merge("name" => ConferenceAnswers.day_name(self["starts"], day["auto"]) || day["name"].to_s) : day }.map { |day| extra_asked?(day) ? day : day.merge("included" => "yes", "part" => "") }

    # Whether a day itself can cost extra on top of the full conference. The
    # levy rules charge a day's own extra levy once for a couple, and to
    # those who aren't attending, so it goes on Attending, which each
    # person chooses, and where there's no such choice it isn't asked for.
    # A day that's had its own ("levied") before the guide keeps it.
    def extra_asked?(day) = day["levied"] || day["kind"] == "any" || (day["kind"] == "none" && day["optout"] == "yes")

    def day(key) = days.find { _1["key"] == key }

    # The boxes for the days, with one to spare.
    def day_rows = [*days, {}]

    def questions = QUESTIONS
    def problems(question) = (@problems ||= {})[question] ||= send(:"#{question}_problems")
    def answered?(question) = Array(self["seen"]).include?(question) && problems(question).empty?
    def next_to_do = QUESTIONS.find { _1 != "check" && !answered?(_1) } || "check"
    def reached?(question) = QUESTIONS.include?(question) && QUESTIONS.index(question) <= QUESTIONS.index(next_to_do)
    def after(question) = QUESTIONS[QUESTIONS.index(question) + 1]
    def before(question) = QUESTIONS[[QUESTIONS.index(question) - 1, 0].max]

    # Keeps what was typed for a question, whether or not it will do.
    def save(question, posted)
      given = FIELDS.fetch(question, []).select { posted.key?(_1) }.to_h { |key| [key, clean(posted[key])] }
      given["name"] = given["name"].first(NAME) if given.key?("name")
      given.merge!(case question
                   when "days" then { "days" => days_from(posted["days"]) }
                   when "choices" then { "days" => choices_from(posted["days"]) }
                   when "prices" then prices_from(posted)
                   when "registrars" then { "registrars" => Array(posted["registrars"]).grep(String).map(&:strip).reject(&:empty?).first(MOST) }
                   else {}
                   end)
      given["days"] = only_extras if question == "booking" && given["booking"] == "full" && by_day?
      given["days"] = suggested_days(given) if question == "about" && !Array(self["seen"]).include?("days") && self["days"].all? { _1["auto"] } && self["from"].nil? && !reuse?
      @saved.update!(answers: answers.merge(given, "seen" => Array(self["seen"]) | [question]))
      @days = @problems = @readers = nil
    end

    # The registrars, as [what was typed, the reader or nil].
    def registrars = @readers ||= Array(self["registrars"]).map { [_1, reader(_1)] }

    # What people would pay, worked out by the same rules as a registration:
    # by rate, one person and a couple for it all, then one person for the
    # first day. Choices that cost extra aren't counted.
    def samples
      rates = { "price" => Rate.ordinary, "early" => Rate.new(early: true, outside: false), "outside" => Rate.new(early: false, outside: true), "outside_early" => Rate.new(early: true, outside: true) }
      price_fields.to_h { |field| [field, sample(rates[field])] }
    end

    def registered = @registered ||= conference ? Registration.where(conference_group_id: conference.id).count : 0

    private

    def gt(key, **) = I18n.t("conference_extension.guide.#{key}", **)
    def clean(value) = value.to_s.gsub("\r\n", "\n").strip
    def rows_in(posted) = (posted.respond_to?(:to_unsafe_h) ? posted.to_unsafe_h : posted).then { _1.is_a?(Hash) ? _1.values.grep(Hash) : [] }

    # One for each date.
    def suggested_days(given)
      first, last = Settings.date(given["starts"]), Settings.date(given["ends"])
      return [] unless first

      (0..((last || first) - first).to_i.clamp(0, LONGEST - 1)).map { |i| new_day("auto" => i, "key" => "d#{i}") }
    end

    def new_day(given) = { "name" => "", "description" => "", "kind" => "none", "optout" => "no", "options" => [], "included" => "yes", "part" => "" }.merge(given)

    # In the order they were posted. A new one without a name is dropped,
    # and one the site has stays even if it isn't posted.
    def days_from(posted)
      number = days.filter_map { _1["key"][/\An(\d+)\z/, 1]&.to_i }.max.to_i
      given = rows_in(posted).first(MOST).filter_map do |row|
        name, description = clean(row["name"]).first(NAME), clean(row["description"])
        there = day(row["key"].to_s)
        next if name.empty? && (there.nil? || there["id"].nil? || reuse?)

        kept = there || new_day("key" => "n#{number += 1}")
        kept = kept.except("auto") unless kept["auto"] && name == kept["name"]
        kept.merge("name" => name, "description" => description)
      end
      taken_out = reuse? ? rows_in(posted).select { clean(_1["name"]).empty? }.map { _1["key"].to_s } : []
      given.uniq { _1["key"] } + days.select { |day| day["id"] && !taken_out.include?(day["key"]) && given.none? { _1["key"] == day["key"] } }
    end

    # What people choose on each day. More are typed one to a line.
    def choices_from(posted)
      rows = rows_in(posted).index_by { _1["key"] }
      days.map do |day|
        row = rows[day["key"]] or next day
        there = rows_in(row["options"])
        options = day["options"].each_with_index.filter_map do |option, i|
          name = there[i] ? clean(there[i]["name"]).first(NAME) : option["name"]
          option.merge("name" => name) unless name.empty? && (option["id"].nil? || reuse?)
        end
        more = row["more"].to_s.lines.map { _1.strip.first(NAME) }.reject(&:empty?).first(MOST)
        more = more.map { { "name" => _1, "description" => "", "price" => "", "included" => by_day? ? "yes" : "no", "part" => "" } }
        kind = day["options"].any? { _1["id"] } ? day["kind"] : KINDS.find { _1 == row["kind"] } || "none"
        day = day.merge("attending" => nil) if reuse? && kind != "any"
        day.merge("kind" => kind, "optout" => row["optout"] == "yes" ? "yes" : "no", "options" => options + more)
      end
    end

    def prices_from(posted)
      rows = rows_in(posted["days"]).index_by { _1["key"] }
      priced = ->(row, typed, fields) { typed ? row.merge(fields.select { typed.key?(_1) }.to_h { [_1, clean(typed[_1]).delete("$, ")] }) : row }
      full = posted["full"].respond_to?(:to_unsafe_h) ? posted["full"].to_unsafe_h : {}
      { "full" => priced[self["full"], full, PRICES],
        "days" => days.map do |day|
          row = rows[day["key"]]
          typed = rows_in(row && row["options"])
          priced[day, row, [*PRICES, "included", "part"]].merge("options" => day["options"].each_with_index.map { |option, i| priced[option, typed[i], %w[price included part]] })
        end }
    end

    # Changing to the full conference only: what each option adds to it.
    def only_extras
      days.map do |day|
        day.merge("options" => day["options"].map do |option|
          price = { "yes" => "", "part" => option["part"] }.fetch(option["included"], option["price"])
          option.merge("price" => price, "included" => "no", "part" => "")
        end)
      end
    end

    # The reader a registrar's box names: by the id it ends with, an email
    # address, or a name only one has.
    def reader(line)
      readers = RadiantReader::Reader
      return readers.find_by(id: line[/\((\d+)\)\z/, 1]) if line.match?(/\(\d+\)\z/)
      return readers.where("LOWER(email) = ?", line.downcase).first if line.include?("@")

      forename, surname = line.split(/\s+/, 2).map(&:downcase)
      found = readers.where("LOWER(name) = ?", line.downcase).or(readers.where("LOWER(forename) = ? AND LOWER(surname) = ?", forename, surname)).limit(2).to_a
      found.first if found.one?
    end

    Priced = Struct.new(:id, :conference_price, :early_bird_price, :non_member_price, :non_member_early_bird_price, :extra_levy, :day_registration_fee)
    Booked = Struct.new(:group_ids, :partner_group_ids, :single_or_couple, :levy) do
      def couple? = single_or_couple == "couple"
      def save = true
    end
    private_constant :Priced, :Booked

    def sample(rate)
      top = Priced.new(0, *PRICES.map { number(self["full"][_1]) }, nil, by_day? ? number(self["fee"]) : nil)
      top.conference_price = nil unless full?
      others = days.each_with_index.map { |day, i| Priced.new(i + 1, *PRICES.map { number(day[_1]) }, (extra(day) if day["levied"])) }
      attending = days.each_with_index.reject { |day, _| day["levied"] || extra(day).nil? }
      chosen = attending.each_with_index.flat_map { |(_, day), i| %w[option partner_option].map { ["conference_day_#{day + 1}_#{_1}", others.size + 1 + i] } }.to_h
      extras = attending.each_with_index.map { |(day, _), i| Priced.new(others.size + 1 + i, nil, nil, nil, nil, extra(day)) }
      groups = [top, *others, *extras].map { |group| group.dup.tap { _1.conference_price = rate.price(group) } }
      groups.each { |group| group.define_singleton_method(:is_conference_group?) { true } }
      finder = Object.new
      finder.define_singleton_method(:conference_groups_holder) { groups.first }
      finder.define_singleton_method(:find) { |ids| ids.is_a?(Array) ? ids.map { groups[_1] } : groups[ids.to_i] }
      levy = lambda do |ids, who|
        Booked.new(ids, [], who).tap { CalculatesConferenceLevy.update_subscription_levy_and_group_ids_from_params(_1, chosen, groups: finder) }.levy
      end
      all = [top, *others].map(&:id)
      { "one" => levy[all.dup, "single"], "couple" => levy[all.dup, "couple"], **(by_day? && others.size > 1 ? { "day" => levy[[1], "single"] } : {}) }
    end

    def number(typed) = (typed.to_i if typed.to_s.match?(/\A\d+\z/))

    # What it adds to the full conference.
    def extra(row)
      amount = { "no" => row["price"], "part" => row["part"] }[row["included"]]
      number(amount).then { _1 if _1.to_i.positive? }
    end

    def about_problems
      found = []
      name = self["name"].to_s
      found << gt("problems.name") if name.empty?
      found << gt("problems.name_taken", name:) if name.present? && name != was["name"] && RadiantReader::Group.exists?(name:)
      first, last = %w[starts ends].map { Settings.date(self[_1]) }
      found << gt("problems.dates") if %w[starts ends].any? { self[_1].present? && Settings.date(self[_1]).nil? } || (last && first.nil?)
      found << gt("problems.dates_order") if first && last && (last < first || last - first >= LONGEST)
      found
    end

    def days_problems
      names = days.map { _1["name"].to_s }
      twice = names.reject(&:empty?).group_by(&:downcase).values.select(&:many?).map(&:first)
      [(gt("problems.day_names") if names.any?(&:empty?)), *twice.map { gt("problems.twice", name: _1) }].compact
    end

    def choices_problems
      days.flat_map do |day|
        names = day["options"].map { _1["name"].to_s }
        fewest = { "one" => day["optout"] == "yes" ? 1 : 2, "any" => 1 }.fetch(day["kind"], 0)
        fewest = 1 if day["id"] && day["options"].any? { _1["id"] }
        [(gt("problems.choices", day: day["name"]) if names.size < fewest),
         (gt("problems.choices_none", day: day["name"]) if day["kind"] == "none" && names.any?),
         (gt("problems.choice_names", day: day["name"]) if names.any?(&:empty?)),
         *names.reject(&:empty?).group_by(&:downcase).values.select(&:many?).map { gt("problems.twice", name: _1.first) }].compact
      end
    end

    def booking_problems
      return [gt("problems.choose")] unless BOOKINGS.include?(self["booking"])

      [(gt("problems.no_days") if !full? && days.empty?), (gt("problems.early_until") if early? && Settings.date(self["early_until"]).nil?),
       (gt("problems.no_members_group") if outside? && RadiantMembershipManager.organisation.members_group_id.nil?)].compact
    end

    def prices_problems
      found = []
      found << gt("problems.full_price") if full? && self["full"]["price"].blank?
      used = [*(self["full"].slice(*price_fields).values if full?), *(self["fee"] if by_day?)]
      days.each do |day|
        used += day.slice(*price_fields).values if by_day?
        rows = [*([day] if by_day? && full? && extra_asked?(day)), *day["options"]]
        rows.each do |row|
          used << row["price"]
          next unless full? && row["included"] == "part"

          used << row["part"]
          found << gt("problems.part", name: row["name"]) if row["part"].blank?
        end
      end
      found << gt("problems.whole_dollars") if used.any? { _1.present? && number(_1).nil? }
      found
    end

    def registrars_problems = registrars.reject(&:last).map { |line, _| gt("problems.reader", name: line) }
    def form_problems = []

    def pages_problems
      found = []
      if self["home"] == "use" then found << gt("problems.no_page", path: self["path"]) if page_at(self["path"]).nil?
      elsif self["home"] == "make"
        found << gt("problems.no_root") if ::Page.root.nil?
        found << gt("problems.page_there", path: "/#{slug(self["name"])}/") if ::Page.root&.children&.exists?(slug: slug(self["name"]))
      end
      found
    rescue ::Page::MissingRootPageError
      [gt("problems.no_root")]
    end

    def check_problems = []
  end
end
