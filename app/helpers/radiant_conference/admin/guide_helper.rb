module RadiantConference
  module Admin
    # The conference's guided setup's boxes, and its list at the end.
    module GuideHelper
      def gt(key, **) = t("conference_extension.guide.#{key}", **)

      # one of the answers' boxes, with its label and note.
      def cg_box(name, value = @guide[name], rows: nil, **options)
        id = "guide_#{name}"
        note = gt("fields.#{name}.note", default: "")
        options["aria-describedby"] = "#{id}_note" if note.present?
        box = rows ? text_area_tag(name, value, id:, rows:, **options) : text_field_tag(name, value, id:, **options)
        tag.div(safe_join([label_tag(id, gt("fields.#{name}.label")), (tag.span(note, class: "note", id: "#{id}_note") if note.present?), box].compact), class: "field")
      end

      # Radio buttons, each a card with its explanation.
      def cg_choices(name, values, legend, now: @guide[name], field: name, id: "guide_#{name}", hide_legend: false)
        cards = values.map do |value|
          note = gt("choices.#{name}.#{value}.note", default: "")
          tag.label(safe_join([radio_button_tag(field, value, now == value, id: "#{id}_#{value}", data: { value: }),
                               tag.span(safe_join([gt("choices.#{name}.#{value}.label"), (tag.small(note) if note.present?)].compact))]), class: "choice")
        end
        tag.fieldset(safe_join([tag.legend(legend, class: ("hidden_legend" if hide_legend)), *cards]), class: "choices")
      end

      def cg_yes_no(name, legend) = cg_choices(name, %w[yes no], legend)

      # A box for a price in whole dollars.
      def cg_price(field, value, label, id)
        tag.div(safe_join([label_tag(id, label), text_field_tag(field, value, id:, inputmode: "numeric", size: 6)]), class: "price")
      end

      # Whether the full conference covers it.
      def cg_included(field, row, id)
        select = select_tag("#{field}[included]", options_for_select(Guide::INCLUDED.map { [gt("choices.included.#{_1}"), _1] }, row["included"]), id: "#{id}_included")
        part = tag.div(safe_join([label_tag("#{id}_part", gt("prices.part")), text_field_tag("#{field}[part]", row["part"], id: "#{id}_part", inputmode: "numeric", size: 6)]), class: "part")
        safe_join([tag.div(safe_join([label_tag("#{id}_included", gt("prices.included")), select]), class: "included"), part])
      end

      def cg_money(amount) = number_to_currency(amount, precision: 0)
      def cg_dollars(typed) = typed.present? ? cg_money(typed.to_i) : gt("check.no_price")

      # "Field trip: price $25 (now $20)"
      def cg_change(row, columns)
        said = columns.map do |column, (new, now)|
          shown = ->(value) { value.nil? || value == "" ? gt("check.blank") : value.is_a?(Integer) ? cg_money(value) : strip_tags(value.to_s).truncate(120) }
          gt("check.was", what: gt("check.columns.#{column}"), new: shown[new], now: shown[now])
        end
        "#{(columns[:name]&.last || row["name"])}: #{said.join("; ")}"
      end

      # A new day or option, with what it costs.
      def cg_new(row, day: false)
        costs = if day
                  @guide.by_day? ? @guide.price_fields.filter_map { |field| "#{gt("prices.#{field}")} #{cg_dollars(row[field])}" if row[field].present? } : []
                elsif row["price"].present?
                  [cg_dollars(row["price"])]
                else []
                end
        if @guide.full? && @guide.by_day? && costs.any?
          costs << (row["included"] == "part" ? gt("check.part", amount: cg_dollars(row["part"])) : gt("check.included_#{row["included"]}"))
        end
        [row["name"], *costs].join(", ")
      end

      def cg_setting(key, value)
        shown = case value
                when "true" then t("yes")
                when "false" then t("no")
                when "" then gt("check.blank")
                else value.lines.map(&:strip).join(", ")
                end
        "#{t("config.#{key}").upcase_first}: #{shown}"
      end
    end
  end
end
