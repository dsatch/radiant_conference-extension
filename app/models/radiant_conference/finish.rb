module RadiantConference
  # Finishing a conference, or removing one from before (Readers →
  # Conference; Dean, 28 December 2026). Its registrations are always saved
  # as a spreadsheet first, and nothing is cleared unless that can be read
  # back. Then it's all done, or none of it.
  #
  # The groups can be kept for the next conference, with everyone taken out
  # ("reuse"); kept as they are, registrations and all ("keep"); or deleted.
  # People's accounts are never touched.
  class Finish
    PAGES = %w[keep unpublish delete].freeze

    attr_reader :conference, :groups_choice, :pages_choice, :page_ids

    def initialize(conference, groups: nil, pages: nil, page_ids: nil, typed: nil, downloaded: false)
      @conference = conference
      @groups_choice = current? ? FinishedConference::CHOICES.find { _1 == groups } || "reuse" : "delete"
      @pages_choice = PAGES.find { _1 == pages } || "keep"
      @pages = FinishPages.new(conference)
      @page_ids = page_ids ? page_ids.map(&:to_i) & @pages.list.map(&:id) : @pages.ticked
      @typed, @downloaded = typed, downloaded
    end

    def current? = conference.id == Conference.current&.id
    def record = @record ||= FinishedConference.for(conference)
    def sheet = @sheet ||= FinalSheet.new(conference)
    def pages = @pages.list
    def clears? = groups_choice != "keep"

    # Those who owe something still.
    def unpaid = sheet.registrations.select { !_1.paid? && _1.levy.to_i.positive? }
    def others = sheet.memberships.map(&:reader_id).uniq.size

    # The groups' own messages, which next year's people would get too.
    def messages
      permitted = RadiantReader::Permission.where(permitted_type: RadiantReader::Message.polymorphic_name, group_id: conference.groups.map(&:id))
      RadiantReader::Message.where(id: permitted.select(:permitted_id)).to_a
    end

    # Whether the spreadsheet has to be saved now: not for one that's been
    # saved, if nothing has changed since.
    def needs_sheet?
      return false if sheet.empty?
      return true unless record&.sheet_saved_at && (!SheetStore.available? || SheetStore.there?(record.sheet))

      sheet.registrations.any? { _1.updated_at > record.sheet_saved_at }
    end

    def problems
      [(t("problems.typed", name: conference.name) if clears? && @typed.to_s.squish.casecmp?(conference.name.squish) != true),
       (t("problems.download") if needs_sheet? && !SheetStore.available? && !@downloaded), *page_problems].compact
    end

    # Gives what went wrong, as sentences.
    def finish!
      return problems if problems.any?

      asset = nil
      if needs_sheet? && SheetStore.available?
        asset = SheetStore.save(sheet) or return [t("problems.sheet")]
      end
      saved = needs_sheet?
      begin
        ActiveRecord::Base.transaction { carry_out!(asset, saved) }
        []
      rescue Changed
        asset&.destroy
        [t("problems.changed")]
      rescue StandardError
        asset&.destroy
        raise
      ensure
        # Radiant's copy of the settings isn't undone with the database.
        ::Radiant::Config.initialize_cache
      end
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed => e
      [t("problems.failed", why: e.message)]
    end

    Changed = Class.new(StandardError)

    private

    def t(key, **) = I18n.t("conference_extension.finish.#{key}", **)

    # Deleting a page deletes those below it, so they have to be ticked too.
    def page_problems
      return [] unless pages_choice == "delete"

      pages.select { page_ids.include?(_1.id) }.filter_map do |page|
        left = @pages.below(page).reject { page_ids.include?(_1.id) }
        t("problems.below", title: page.title, titles: left.map(&:title).to_sentence) if left.any?
      end
    end

    def carry_out!(asset, saved)
      was_current = current?
      details = snapshot
      if was_current
        ::Radiant::Config[Settings::OPEN] = "false"
        ::Radiant::Config[Settings::ROOT] = ""
      end
      raise Changed unless FinalSheet.new(Conference.with_id(conference.id)).mark == sheet.mark

      found = record || FinishedConference.new(conference_group_id: conference.id, details:)
      found.assign_attributes(name: conference.name, groups_choice:)
      found.assign_attributes(asset_id: asset&.id, sheet_saved_at: Time.current) if saved
      found.conference_group_id = nil if groups_choice == "delete"
      found.save!

      forget_guide
      pages!
      return unless clears?

      Registration.where(id: sheet.registrations.map(&:id)).delete_all
      RadiantReader::Membership.where(id: sheet.memberships.map(&:id)).destroy_all
      # Pages first, above, so only those kept are unpublished with it.
      RadiantReader::Group.find(conference.id).destroy! if groups_choice == "delete"
    end

    def snapshot
      home = conference.homepage
      fields = %w[starts ends venue].to_h { |name| [name, home&.field("conference_#{name}")&.content.to_s] }
      fields.merge("registrars" => RegistrationFlow.registrar_ids(home&.field(GuideWork::REGISTRARS)&.content))
    end

    # Answers part way through changing it, or starting from it.
    def forget_guide
      guide = Guide.new
      guide.forget! if [guide["conference"], (guide["from"] if groups_choice == "delete")].include?(conference.id)
    end

    def pages!
      return if pages_choice == "keep" || page_ids.empty?
      # As the reader does when a page's group is deleted.
      return ::Page.where(id: page_ids).update_all(status_id: ::Status[:draft].id, updated_at: Time.current) if pages_choice == "unpublish"

      # Those below first, as deleting a page takes them with it.
      pages.select { page_ids.include?(_1.id) }.sort_by { @pages.below(_1).size }.each { ::Page.find_by(id: _1.id)&.destroy! }
      RadiantReader::Group.where(homepage_id: page_ids).update_all(homepage_id: nil)
    end
  end
end
