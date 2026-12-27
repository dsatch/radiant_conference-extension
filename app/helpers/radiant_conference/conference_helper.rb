module RadiantConference
  module ConferenceHelper
    def ct(key, **values) = t("conference_extension.#{key}", **values)

    # A group's name. An admin can hide part of one from the site with
    # <r:hide>, as the old receipt respected.
    def group_name(group) = GroupNames.plain(plain_name(group.name), conference: top_name(group))

    # The name of the conference a group is in.
    def top_name(group)
      return if group.parent_id.nil?

      (@top_names ||= {})[group.root_id] ||= RadiantReader::Group.find_by(id: group.root_id)&.name.to_s
    end

    def plain_name(name)
      return name.to_s unless name.to_s.include?("<r:")

      home = ::Page.find_by(parent_id: nil)
      (home ? home.send(:parse, name) : name.gsub(%r{<r:hide\s*/?>.*?(</r:hide>|\z)}m, "")).strip
    end

    # Whether anyone can register now, and what for.
    def registration_open? = Settings.registration_open?

    # Which prices the form shows, where that isn't obvious.
    def rate_notes(rate)
      [(ct("form.early_bird", date: l(Settings.early_until, format: "%-d %B %Y")) if rate.early),
       (ct("form.non_member") if rate.outside)].compact
    end

    # Dollars, without cents unless there are some.
    def price(amount) = amount && number_to_currency(amount, precision: 0)

    def registration_url_for(registration)
      registration.new_record? ? conference_subscriptions_path : conference_subscription_path(registration)
    end

    # A PDF among the conference page's assets: the form to post.
    def conference_form_pdf(conference)
      page = conference.homepage
      return unless page.respond_to?(:assets)

      page.assets.find_by(asset_content_type: "application/pdf")
    end

    def conference_script = javascript_include_tag("conference", type: "module")
  end
end
