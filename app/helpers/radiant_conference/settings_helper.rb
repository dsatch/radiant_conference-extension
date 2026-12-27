module RadiantConference
  # The conference's settings: Radiant's own fields, with a box of several
  # lines for an address.
  module SettingsHelper
    def edit_conference_config(key)
      return date_config(key) if key == Settings::EARLY_UNTIL
      return edit_config(key) unless Settings::MULTILINE.include?(key)

      id = key.gsub(/\W/, "_")
      safe_join([label_tag(id, t("config.#{key}").titlecase),
                 text_area_tag("config[#{key}]", ::Radiant::Config[key], class: "textarea", id:, rows: 4)])
    end

    # A refused date comes back with what's wrong with it.
    def date_config(key)
      setting = setting_for(key)
      id = key.gsub(/\W/, "_")
      problem = tag.span(setting.errors[:value].first, class: "error") if setting.errors[:value].present?
      safe_join([label_tag(id, t("config.#{key}").titlecase), date_field_tag("config[#{key}]", setting.value, class: "textbox", id:), problem].compact)
    end

    def show_conference_config(key)
      return show_config(key) unless Settings::MULTILINE.include?(key)

      safe_join([content_tag(:label, t("config.#{key}").titlecase),
                 content_tag(:span, safe_join(::Radiant::Config[key].to_s.lines.map(&:strip), tag.br))])
    end
  end
end
