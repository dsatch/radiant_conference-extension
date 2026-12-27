module RadiantConference
  # No two reader groups can have the same name, but most conferences have
  # a dinner. Where a name is taken, the guided setup adds the
  # conference's to it: "Dinner (Conference 2027)", or, for two in one
  # conference, "Dinner (Friday 12 March, Conference 2027)". The form and
  # the receipt leave that out.
  module GroupNames
    module_function

    def plain(name, conference:)
      name = name.to_s
      conference.to_s.empty? ? name : name.sub(/ \((?:[^()]*, )?#{Regexp.escape(conference)}\)\z/, "")
    end

    # The first of these that free says isn't taken.
    def free(name, conference:, day: nil)
      tries = [name, "#{name} (#{conference})", *("#{name} (#{day}, #{conference})" if day)]
      (tries.lazy + (2..).lazy.map { "#{name} (#{[day, _1].compact.join(" ")}, #{conference})" }).find { yield _1 }
    end
  end
end
