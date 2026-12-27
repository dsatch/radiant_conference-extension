module RadiantConference
  # What's worth a look before a conference's registration is opened, for
  # Readers → Conference. None of it stops it opening.
  class SetupChecks
    def initialize(conference) = @conference = conference

    # As [what, the page to edit or nil].
    def suggestions
      return [] unless @conference

      home = @conference.homepage
      return [[:no_page, nil]] unless home

      draft = home unless home.published?
      [([:draft, draft] if draft), ([:no_registrars, nil] unless registrars?),
       ([:no_payments, nil] unless RadiantMembershipManager::OnlinePayments.available?),
       ([:early_bird_over, nil] if Settings.early_until && Settings.early_until < Date.current)].compact
    end

    private

    def registrars?
      ids = RegistrationFlow.registrar_ids(@conference.homepage.field(GuideWork::REGISTRARS)&.content)
      RadiantReader::Reader.exists?(id: ids)
    end
  end
end
