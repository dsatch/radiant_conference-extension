module RadiantConference
  module ConferenceHelper
    def ct(key, **values) = t("conference_extension.#{key}", **values)

    # A group's name. An admin can hide part of one from the site with
    # <r:hide>, as the old receipt respected.
    def group_name(group) = plain_name(group.name)

    def plain_name(name)
      return name.to_s unless name.to_s.include?("<r:")

      home = ::Page.find_by(parent_id: nil)
      (home ? home.send(:parse, name) : name.gsub(%r{<r:hide\s*/?>.*?(</r:hide>|\z)}m, "")).strip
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
