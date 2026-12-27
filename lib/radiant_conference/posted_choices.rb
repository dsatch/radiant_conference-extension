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
  # - Where people can't book by the day, it's always the full conference.
  # - What's ticked below an option counts for whoever chose it (Extras).
  #
  # errors says what's still to choose: something, and an option for each
  # chosen day that has any (the partner's too), as the old form's script
  # asked.
  class PostedChoices
    S = RegistrationStatus

    attr_reader :group_ids

    # groups: the conference group and all below it, in order; holder: the
    # conference group; by_day: whether days can be booked on their own.
    def initialize(params, groups:, holder:, couple:, by_day: true)
      @params = params.to_h.transform_keys(&:to_s)
      @groups = groups
      @holder = holder
      @couple = couple
      @ticked = Array(@params["group_ids"]).map(&:to_i)
      @group_ids = tidy(by_day ? @ticked : [holder.id])
    end

    # What the member and the partner ticked below their options.
    def member_extras = extras(@ticked, :option_name)
    def partner_extras = @couple ? extras(Array(@params["partner_extras"]), :partner_name) : []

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

    def extras(ids, name) = Extras.chosen(ids, options: chosen_days.map { option_params[send(name, _1)].to_i }, groups: @groups)

    # The conference and its days.
    def tidy(ids)
      boxes = @groups.reject { S.ancestor_ids(_1).size >= 2 }.map(&:id)
      ids = boxes & ids
      day_ids = days.map(&:id)
      return boxes & (ids | day_ids) if ids.include?(@holder.id)

      day_ids.any? && (day_ids - ids).empty? ? boxes & (ids | [@holder.id]) : ids
    end
  end
end
