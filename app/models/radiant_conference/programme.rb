module RadiantConference
  # What the conference's tags show (PageTags), as HTML: its groups, with
  # their prices.
  class Programme
    include ActionView::Helpers::TagHelper
    include ActionView::Helpers::OutputSafetyHelper
    include ActionView::Helpers::SanitizeHelper
    include ActionView::Helpers::NumberHelper
    include ActionView::Helpers::UrlHelper
    include ConferenceHelper

    def initialize(conference) = @conference = conference

    def name(group) = group_name(group)
    def open? = Settings.registration_open? && @conference.id == Conference.current&.id

    # A description is shown as it is on the registration form, in a
    # paragraph if it has no tags of its own.
    def description(group)
      words = group.description.to_s.strip
      return "" if words.empty?

      words.match?(/<\w/) ? sanitize(words) : safe_join(words.split(/\n\s*\n/).map { tag.p(_1.strip) }, "\n")
    end

    def details
      lines = [[dt("when"), dates], [dt("where"), field("venue")]].select { _2.present? }
      safe_join(lines.map { |label, value| tag.p(safe_join([tag.strong("#{label}:"), " ", value])) }, "\n")
    end

    def days
      items = @conference.children(@conference.holder).map do |day|
        home = day.homepage
        title = home&.published? ? link_to(name(day), home.path) : name(day)
        tag.li(safe_join([tag.strong(title), description(day), choices(day)]))
      end
      items.any? ? tag.ul(safe_join(items), class: "conference_programme") : ""
    end

    def prices
      holder = @conference.holder
      by_day = Settings.book_by_day?
      rows = [([dt("full"), amounts(holder)] if holder.conference_price)]
      if by_day
        rows << [dt("by_day_fee"), flat(holder.day_registration_fee)] if holder.day_registration_fee.to_i.positive?
        rows += @conference.children(holder).map { |day| [name(day), amounts(day)] if day.conference_price }
      end
      rows += @conference.children(holder).flat_map { |day| extras(day, by_day) }
      rows = rows.compact
      rows.any? ? table(rows) : ""
    end

    def registrar_links
      base = "/conference_subscriptions"
      links = [[ct("invite.link"), "#{base}/invite"], [ct("guide.pages.all"), base], [ct("email.all"), "#{base}/email"]]
      tag.ul(safe_join(links.map { |words, path| tag.li(link_to(words, path)) })) + tag.h2(ct("guide.pages.each")) + tree([@conference.holder])
    end

    def t(key, **) = I18n.t(key, **)
    def l(value, **) = I18n.l(value, **)

    private

    def dt(key, **) = ct("guide.pages.#{key}", **)
    def field(name) = @conference.homepage&.field("conference_#{name}")&.content.presence

    # "12 to 14 March 2027"
    def dates
      first, last = Settings.date(field("starts")), Settings.date(field("ends"))
      return unless first
      return l(first, format: "%A %-d %B %Y") if last.nil? || last == first

      start = first.year != last.year ? "%-d %B %Y" : first.month != last.month ? "%-d %B" : "%-d"
      dt("dates", from: l(first, format: start), to: l(last, format: "%-d %B %Y"))
    end

    # Attending and Not attending are for the form: here it's what there is
    # for those who attend.
    def choices(group)
      items = @conference.children(group).reject { answer?(_1, group, "not_attending") }
      items = items.flat_map { answer?(_1, group, "attending") ? @conference.children(_1) : [_1] }
      return if items.empty?

      tag.ul(safe_join(items.map { |item| tag.li(safe_join([name(item), description(item), choices(item)].compact, " ")) }))
    end

    def answer?(option, day, kind) = name(option).casecmp?(ct("guide.choices.#{kind}", day: name(day)))

    def columns
      @columns ||= begin
        early, outside = !Settings.early_until.nil?, Settings.non_member_prices?
        [[outside ? dt("members") : dt("price"), Rate.ordinary],
         ([dt(outside ? "members_early" : "early", date: until_date), Rate.new(early: true, outside: false)] if early),
         ([dt("outside"), Rate.new(early: false, outside: true)] if outside),
         ([dt("outside_early", date: until_date), Rate.new(early: true, outside: true)] if early && outside)].compact
      end
    end

    def until_date = l(Settings.early_until, format: "%-d %B %Y")
    def amounts(group) = columns.map { |_, rate| rate.price(group) }
    def flat(amount) = columns.map { amount }

    # What a day's options cost by the day, and what they and the day add
    # to the full conference.
    def extras(day, by_day)
      full = @conference.holder.conference_price.to_i.positive?
      options = @conference.groups.select { _1.ancestor_ids.size > 1 && _1.ancestor_ids[1] == day.id }
      [day, *options].filter_map do |option|
        own, extra = (option.conference_price.to_i unless option == day).to_i, option.extra_levy.to_i
        next if option == day && !full

        if by_day && own.positive? then [option_words(option, own, extra, full), flat(own)]
        elsif extra.positive? then [dt("on_top", name: name(answer?(option, day, "attending") ? day : option)), flat(extra)]
        end
      end
    end

    def option_words(option, own, extra, full)
      return name(option) if !full || extra == own

      extra.zero? ? dt("covered", name: name(option)) : dt("partly", name: name(option), amount: price(extra))
    end

    def table(rows)
      head = tag.tr(safe_join([tag.td, *columns.map { |words, _| tag.th(words, scope: "col") }]))
      body = rows.map { |words, amounts| tag.tr(safe_join([tag.th(words, scope: "row"), *amounts.map { tag.td(price(_1)) }])) }
      tag.table(tag.thead(head) + tag.tbody(safe_join(body)), class: "conference_prices")
    end

    def tree(groups)
      tag.ul(safe_join(groups.map do |group|
        below = @conference.children(group)
        tag.li(safe_join([link_to(name(group), "/group_admin/#{group.id}"), (tree(below) if below.any?)].compact))
      end))
    end
  end
end
