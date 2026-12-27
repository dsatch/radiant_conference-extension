module RadiantConference
  # What the guided setup (Guide) would make and change, and doing it.
  module GuideWork
    FIELDS = { "early" => :early_bird_price, "outside" => :non_member_price, "outside_early" => :non_member_early_bird_price }.freeze
    REGISTRARS = "registrar_access_reader_ids".freeze

    # The settings that would change, as key => value.
    def settings
      new = { Settings::BY_DAY => by_day?.to_s, Settings::EARLY_UNTIL => early? ? self["early_until"] : "", Settings::NON_MEMBERS => outside?.to_s,
              Settings::FLIGHT => (self["flight"] == "yes").to_s }
      %w[receipt_name receipt_postal_address receipt_tax_number].each { |name| new["conference.#{name}"] = self["own_receipt"] == "yes" ? self[name].to_s : "" }
      new.reject do |key, value|
        now = Settings::DEFINITIONS[key][:type] == :boolean ? Settings.on?(key).to_s : ::Radiant::Config[key].to_s.gsub("\r\n", "\n")
        value == now
      end
    end

    # A day's or an option's groups that would be made, or changed, as
    # [row, {column => [new, now]}], in order. There's nothing for one
    # that stays as it is.
    def changes
      return [] unless conference

      now = Array(was["days"]).index_by { _1["key"] }
      top = differences(conference.holder, top_columns(answers), top_columns(was, was))
      rows = days.select { _1["id"] }.flat_map do |day|
        before = now[day["key"]]
        old_options = before["options"].index_by { _1["id"] }
        [[day, before, :day_columns], *([[day.merge("id" => day["attending"], "name" => attending_name(day)), before, :attending_columns]] if day["attending"]), *day["options"].select { _1["id"] }.map { [_1, old_options[_1["id"]], :option_columns] }]
      end
      found = rows.filter_map do |row, before, columns|
        group = conference.group(row["id"]) or next
        [row, differences(group, send(columns, row), send(columns, before, was))]
      end
      [[answers.slice("name", "description"), top], *found].select { _2.any? }
    end

    # The page fields that would change, as name => value.
    def fields
      new = %w[starts ends venue].to_h { ["conference_#{_1}", self[_1].to_s] }
      new.select! { |name, value| value != was[name.delete_prefix("conference_")].to_s } if self["home"] == "there"
      ids = registrars.filter_map { _2&.id }.uniq
      new[REGISTRARS] = ids.join(", ") if !there? || self["registrars"] != was["registrars"] || self["home"] != "there"
      new
    end

    def new_days = days.reject { _1["id"] }
    # Those that are staying.
    def reordered?
      now = days.filter_map { _1["id"] }
      there? && now != Array(was["days"]).filter_map { _1["id"] } & now
    end

    # When reusing the last conference's groups, those there's no longer a
    # day or a choice for, which would be deleted. Not attending stays with
    # Attending.
    def gone
      return [] unless reuse? && conference

      now = days.index_by { _1["id"] }
      Array(was["days"]).flat_map do |old|
        day = now[old["id"]] or next [conference.group(old["id"])]
        next conference.children(conference.group(old["id"])) if old["attending"] && day["attending"].nil?

        kept = day["options"].filter_map { _1["id"] }
        old["options"].reject { kept.include?(_1["id"]) }.map { conference.group(_1["id"]) }
      end.compact
    end

    # Their own pages below the conference's, which would be unpublished,
    # not deleted.
    def gone_pages
      ids = gone.flat_map(&:subtree).filter_map(&:homepage_id)
      ids.empty? ? [] : ::Page.where(id: ids, parent_id: conference.homepage&.id).where.not(parent_id: nil).to_a
    end

    # When reusing the last conference's pages, those named after it or one
    # of its days, as [page, its new title].
    def renamed_pages
      return [] unless reuse? && conference

      before = Array(was["days"]).to_h { [_1["id"], _1["name"]] }
      named = days.select { _1["id"] }.map { |day| [conference.group(day["id"])&.homepage, before[day["id"]], day["name"]] }
      named.unshift([conference.homepage, was["name"], self["name"]]) if self["home"] == "there"
      named.select { |page, old, new| page && page.title == old && new != old }.map { |page, _, new| [page, new] }
    end

    # Attending and Not attending, for a day with a new name, as [group, its
    # new name, the day's name]. One that's been called something else keeps
    # it.
    def attending_groups
      return [] unless there? && conference

      before = Array(was["days"]).to_h { [_1["id"], _1["name"]] }
      days.select { _1["id"] && _1["name"] != before[_1["id"]] }.flat_map do |day|
        names = %w[attending not_attending].to_h { |key| [gt("choices.#{key}", day: before[day["id"]]).downcase, gt("choices.#{key}", day: day["name"])] }
        conference.children(conference.group(day["id"])).filter_map do |group|
          new = names[GroupNames.plain(group.name, conference: was["name"]).downcase]
          [group, new, day["name"]] if new
        end
      end
    end

    # The options that would be added to days that are there.
    def new_options = days.select { _1["id"] }.flat_map { |day| names_below(day).map { [day, _1] } }

    # An option's name, taking in Attending and Not attending.
    def names_below(day)
      new = day["options"].reject { _1["id"] }
      return new if day["id"] && day["options"].any? { _1["id"] } && day["optout"] != "yes"

      attending, not_attending = %w[attending not_attending].map { { "name" => gt("choices.#{_1}", day: day["name"]) } }
      attending.merge!("price" => "", "included" => "part", "part" => extra(day).to_s) if by_day? && full? && !day["levied"]
      case day["kind"]
      when "one" then [*new, *([not_attending] if day["optout"] == "yes")]
      when "any" then day["attending"] ? new : [attending, not_attending, *new]
      else day["optout"] == "yes" ? [attending, not_attending] : []
      end
    end

    # The pages it would make, as [kind, title].
    def new_pages
      home = conference&.homepage
      registrar_page = self["registrar_page"] == "yes" && !home&.children&.exists?(slug: registrar_slug)
      [(["home", self["name"]] if self["home"] == "make"), (["registrar", gt("pages.registrar_title")] if registrar_page),
       *(days.select { |day| conference&.group(day["id"])&.homepage_id.nil? }.map { ["day", _1["name"]] } if self["day_pages"] == "yes")].compact
    end

    def nothing_to_do?
      change? && settings.empty? && changes.empty? && fields.empty? && new_days.empty? && new_options.empty? && new_pages.empty? && !reordered? && self["home"] == "there"
    end

    # Makes it all, or none of it. Gives what went wrong, as sentences.
    def create!
      failed = []
      ActiveRecord::Base.transaction do
        page_list, setting_list = new_pages, settings
        pages_to_name = renamed_pages
        remove_groups!
        @top = top = there? ? change_groups! : new_top!
        @names = top.name
        make_days!(top)
        home = home_page!(top)
        fields.each { |name, value| field!(home, name, value) }
        make_pages!(home, page_list)
        reuse_pages!(home, pages_to_name) if reuse?
        setting_list = { Settings::ROOT => top.id.to_s, Settings::OPEN => "false", **setting_list } unless change?
        setting_list.each { |key, value| failed.concat(store(key, value)) }
        raise ActiveRecord::Rollback if failed.any?

        forget!
      end
      failed
    rescue ActiveRecord::RecordInvalid => e
      ["#{e.record.try(:name) || e.record.try(:title)}: #{e.record.errors.full_messages.to_sentence}"]
    ensure
      # Radiant's copy of the settings isn't undone with the database.
      ::Radiant::Config.initialize_cache
    end

    def slug(name) = name.to_s.parameterize.first(100).presence || "conference"

    def page_at(path)
      page = ::Page.find_by_path(path.to_s.sub(%r{\Ahttps?://[^/]+}i, "").strip, false) if path.present?
      page unless page.is_a?(::FileNotFoundPage)
    end

    private

    def registrar_slug = "registrar"

    # What each group's columns would be. from: the answers it's worked out
    # by, so that what was there can be compared.
    def top_columns(row, from = answers)
      full, by_day = from["booking"] != "days", from["booking"] != "full"
      { name: row["name"], description: row["description"].presence, conference_price: (number(row["full"]["price"]) if full),
        **(full ? others(row["full"], from) : {}), **(by_day ? { day_registration_fee: number(row["fee"]) } : {}) }
    end

    def day_columns(row, from = answers)
      full, by_day = from["booking"] != "days", from["booking"] != "full"
      { name: row["name"], description: row["description"].presence, **(by_day ? { conference_price: number(row["price"]), **others(row, from) } : {}),
        **(full && by_day && row["levied"] ? { extra_levy: extra(row) } : {}) }
    end

    # Attending a day: what that adds to the full conference.
    def attending_columns(row, from = answers)
      from["booking"] == "both" && !row["levied"] ? { extra_levy: extra(row) } : {}
    end

    def attending_name(day) = conference.group(day["attending"])&.name.to_s

    # Where only a full conference with a price can be booked, just the
    # extra levy is used, so the price by the day is left for another time.
    def option_columns(row, from = answers)
      only_extra = row["id"] && from["booking"] == "full" && number(from["full"]["price"]).to_i.positive?
      { name: row["name"], **(only_extra ? {} : { conference_price: number(row["price"]) }), **(from["booking"] == "days" ? {} : { extra_levy: extra(row) }) }
    end

    def others(row, from)
      used = [*("early" if from["early_bird"] == "yes"), *("outside" if from["non_members"] == "yes")]
      used << "outside_early" if used.size == 2
      used.to_h { [FIELDS[_1], number(row[_1])] }
    end

    def differences(group, new, now)
      new.filter_map do |column, value|
        before = now.fetch(column) { group[column] }
        [column, [value, before]] if value != before
      end.to_h
    end

    def free_name(name, group: nil, day: nil)
      groups = RadiantReader::Group.where.not(id: group&.id)
      GroupNames.free(name, conference: @names, day:) do |try|
        !groups.exists?(name: try) && (group || !groups.exists?(slug: RadiantReader::Groups.slugify(try)))
      end
    end

    def group!(name, parent: nil, position: nil, day: nil, **columns)
      RadiantReader::Group.new(name: free_name(name, day:), position:, **columns).tap do |group|
        group.parent = parent if parent
        group.save!
      end
    end

    def new_top!
      columns = top_columns(answers)
      @names = columns[:name]
      group!(columns.delete(:name), **columns)
    end

    # A new name for the conference is one for the groups named after it.
    def change_groups!
      top = conference.holder
      @names, before = self["name"], top.name
      rows = days.select { _1["id"] }.flat_map { |day| [[day["id"], nil], *day["options"].filter_map { [_1["id"], day["name"]] if _1["id"] }] }.to_h
      changes.each do |row, columns|
        group = row["id"] ? conference.group(row["id"]) : top
        new = columns.transform_values(&:first)
        new[:name] = free_name(new[:name], group:, day: rows[group.id]) if new.key?(:name) && row["id"]
        group.update!(new)
      end
      attending_groups.each { |group, name, day| group.update!(name: free_name(name, group:, day:)) }
      if @names != before
        conference.groups.reject { _1.id == top.id }.each do |group|
          plain = GroupNames.plain(group.name, conference: before)
          group.update!(name: free_name(plain, group:, day: rows[group.id])) unless plain == group.name
        end
      end
      top
    end

    def make_days!(top)
      order = !there? || reuse? || reordered? || new_days.any?
      @made = days.each_with_index.to_h do |day, i|
        group = day["id"] ? conference.group(day["id"]) : group!(day["name"], parent: top, position: i + 1, **day_columns(day).except(:name))
        group.update!(position: i + 1) if order && group.position != i + 1
        make_options!(group, day)
        [day["key"], group]
      end
    end

    def make_options!(group, day)
      rows = names_below(day)
      return if rows.empty?

      place = group.children.maximum(:position).to_i
      below = group
      if day["kind"] == "any"
        below = RadiantReader::Group.find(day["attending"]) if day["attending"]
        unless day["attending"]
          below, = rows.shift(2).map { group!(_1["name"], parent: group, position: place += 1, day: day["name"], **option_columns(_1).except(:name)) }
        end
        place = below.children.maximum(:position).to_i
      end
      rows.each { |row| group!(row["name"], parent: below, position: place += 1, day: day["name"], **option_columns(row).except(:name)) }
    end

    def home_page!(top)
      return top.homepage if self["home"] == "there"

      page = self["home"] == "use" ? page_at(self["path"]) : page!(self["name"], ::Page.root, home_words(top))
      top.update!(homepage: page)
      page
    end

    def make_pages!(home, list)
      if list.any? { _1.first == "registrar" }
        # Anyone can open it, but what it links to is for registrars only.
        page!(gt("pages.registrar_title"), home, tags(@top, "<p>#{gt("pages.registrar_words")}</p>\n<r:registrar_links />"), slug: registrar_slug)
      end
      return unless self["day_pages"] == "yes"

      @made.each_value.select { _1.homepage_id.nil? }.each do |group|
        name = GroupNames.plain(group.name, conference: @names)
        words = group.description.presence || "<p>#{ERB::Util.h(gt("pages.day_words", name:))}</p>"
        page = page!(name, home, words)
        page.groups << group
        group.update!(homepage: page)
      end
    end

    # No longer the conference that was finished in these groups.
    def reuse_pages!(home, named)
      FinishedConference.where(conference_group_id: @top.id).update_all(conference_group_id: nil)
      named.each do |page, title|
        page.slug = free_slug(slug(title), page.parent) if page.parent && page.slug == slug(page.title)
        page.breadcrumb = title.first(160) if page.breadcrumb == page.title.first(160)
        page.update!(title:)
      end
      return unless self["publish"] == "yes"

      pages = [home, *home.children.where(slug: registrar_slug), *RadiantReader::Group.find(@top.id).children.filter_map(&:homepage)]
      ::Page.where(id: pages.map(&:id)).where.not(status_id: ::Status[:published].id).find_each { _1.update!(status: ::Status[:published]) }
    end

    def remove_groups!
      groups = gone
      return if groups.empty?

      ids = groups.flat_map { _1.subtree.map(&:id) }
      ::Page.where(id: gone_pages.map(&:id)).update_all(status_id: ::Status[:draft].id, updated_at: Time.current)
      RadiantReader::Membership.where(group_id: ids).destroy_all
      groups.each { RadiantReader::Group.find(_1.id).destroy! }
      @conference = nil
    end

    # Tags, so the page keeps up with the groups, for this conference even
    # when the next one is the current one.
    def home_words(top)
      sections = ["<r:description />", "<r:details />",
                  "<r:if_open>\n<p><r:register_link>#{gt("pages.register")}</r:register_link></p>\n</r:if_open>\n<r:unless_open>\n<p>#{gt("pages.not_open")}</p>\n</r:unless_open>"]
      sections << "<h2>#{gt("pages.programme")}</h2>\n<r:programme />" if days.any?
      sections << "<h2>#{gt("pages.prices")}</h2>\n<r:prices />"
      tags(top, sections.join("\n"))
    end

    def tags(top, words) = %(<r:conference id="#{top.id}">\n#{words}\n</r:conference>)

    def page!(title, parent, body, slug: nil)
      page = ::Page.new_with_defaults
      page.assign_attributes(title:, breadcrumb: title.first(160), slug: free_slug(slug || self.slug(title), parent), parent:, status: ::Status[self["publish"] == "yes" ? :published : :draft])
      part = page.parts.find { _1.name == "body" } || page.parts.build(name: "body")
      part.content = body
      page.save!
      page
    end

    def free_slug(slug, parent)
      [slug, *(2..50).map { "#{slug}-#{_1}" }].find { !parent.children.exists?(slug: _1) }
    end

    def field!(page, name, value)
      field = page.fields.find_by(name:) || page.fields.build(name:)
      field.update!(content: value) unless field.new_record? && value.empty?
    end

    # Saved as the settings page would, with its checks.
    def store(key, value)
      setting = ::Radiant::Config.find_or_initialize_by(key:)
      setting.value = value
      []
    rescue ActiveRecord::RecordInvalid
      ["#{I18n.t("config.#{key}")} #{setting.errors[:value].to_sentence}"]
    end
  end
end
