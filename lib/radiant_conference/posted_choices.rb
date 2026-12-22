module RadiantConference
  # What a registration form chose, as the levy rules take it: the ticked
  # groups, and an option for each day. The form's own script keeps the
  # boxes in step; this does the same for whatever is posted:
  #
  # - The full conference takes in every day, and every day is the full
  #   conference, as the old form's tick boxes did.
  # - Only the conference's own groups count, and an option only for a day
  #   that's chosen and that it belongs to.
  #
  # errors says what's still to choose: something, and an option for each
  # chosen day that has any (the partner's too), as the old form's script
  # asked.
  class PostedChoices
    S = RegistrationStatus

    attr_reader :group_ids

    # groups: the conference group and all below it, in order; holder: the
    # conference group.
    def initialize(params, groups:, holder:, couple:)
      @params = params.to_h.transform_keys(&:to_s)
      @groups = groups
      @holder = holder
      @couple = couple
      @group_ids = tidy(Array(@params["group_ids"]).map(&:to_i))
    end

    def days = @days ||= @groups.select { S.parent_id(_1) == @holder.id }
    def options(day) = @groups.select { S.parent_id(_1) == day.id }
    def chosen_days = days.select { group_ids.include?(_1.id) }

    # The day options, named as the levy rules look them up:
    # "conference_day_2_option" => "21".
    def option_params
      chosen_days.flat_map do |day|
        names(day).filter_map do |name|
          id = @params[name].to_i
          [name, id.to_s] if options(day).any? { _1.id == id }
        end
      end.to_h
    end

    # [:nothing_chosen], or [:option_needed or :partner_option_needed, day].
    def errors
      return [[:nothing_chosen]] if group_ids.empty?

      chosen_days.reject { options(_1).empty? }.flat_map do |day|
        [([:option_needed, day] unless option_params.key?(option_name(day))),
         ([:partner_option_needed, day] if @couple && !option_params.key?(partner_name(day)))].compact
      end
    end

    private

    def option_name(day) = "conference_day_#{day.id}_option"
    def partner_name(day) = "conference_day_#{day.id}_partner_option"
    def names(day) = @couple ? [option_name(day), partner_name(day)] : [option_name(day)]

    # The groups with a tick box: all but the days' options.
    def tidy(ids)
      boxes = @groups.reject { S.ancestor_ids(_1).size == 2 }.map(&:id)
      ids = boxes & ids
      day_ids = days.map(&:id)
      return boxes & (ids | day_ids) if ids.include?(@holder.id)

      day_ids.any? && (day_ids - ids).empty? ? boxes & (ids | [@holder.id]) : ids
    end
  end
end
