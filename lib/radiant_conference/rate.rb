module RadiantConference
  # Which of a group's prices someone pays (Dean, 28 December 2026): the
  # ordinary one, or its early-bird price up to the date in the
  # settings, or, where the settings have prices for non-members, its
  # price for them. A blank price is the same as the ordinary one.
  #
  # early: it's early-bird time. outside: they pay as a non-member.
  Rate = Data.define(:early, :outside) do
    def self.ordinary = new(early: false, outside: false)

    # The columns to look in, first to last.
    def columns(group)
      own_price = outside && !group[:non_member_price].nil?
      [(:non_member_early_bird_price if outside && early), (:non_member_price if own_price),
       (:early_bird_price if early && !own_price), :conference_price].compact
    end

    def price(group) = columns(group).lazy.map { group[_1] }.find { !_1.nil? }
  end
end
