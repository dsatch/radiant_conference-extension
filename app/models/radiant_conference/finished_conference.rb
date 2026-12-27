module RadiantConference
  # A conference that's over (Finish): its name, where its spreadsheet is,
  # and its top group while that's still the conference's: nil once the
  # groups are deleted, or another conference is set up in them.
  class FinishedConference < ActiveRecord::Base
    self.table_name = "finished_conferences"
    CHOICES = %w[reuse keep delete].freeze

    # What the next conference starts from that isn't in the groups, as its
    # page may be deleted: starts, ends, venue and registrars (reader ids).
    serialize :details, type: Hash, coder: JSON

    validates :groups_choice, inclusion: { in: CHOICES }

    scope :newest_first, -> { order(id: :desc) }

    def self.for(conference) = newest_first.find_by(conference_group_id: conference.id)

    # The last one, if its groups are still there to start the next from.
    def self.last_kept = newest_first.first&.then { _1 if _1.conference }

    # The last one, to set the next up in its groups, while there's no other
    # and nobody's registered in them.
    def self.reusable
      last = last_kept
      last.conference if last&.reuse? && Conference.current.nil? && Registration.where(conference_group_id: last.conference_group_id).none?
    end

    def conference = Conference.with_id(conference_group_id)
    def reuse? = groups_choice == "reuse"
    def sheet = SheetStore.find(asset_id)
  end
end
