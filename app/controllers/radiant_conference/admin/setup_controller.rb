module RadiantConference
  module Admin
    # Readers → Conference: the current conference, opening and closing its
    # registration, and the guided setup's beginning. Administrators only.
    class SetupController < ::ApplicationController
      include RadiantReader::AdminPages
      helper ConferenceHelper, GuideHelper

      def index
        @conference = Conference.current
        @guide = Guide.new
        @checks = SetupChecks.new(@conference)
        @last = FinishedConference.last_kept unless @conference
        @reusable = FinishedConference.reusable
        @past = past
      end

      def open = turn(true)
      def close = turn(false)

      private

      # Each conference but the current one, as [name, its group if it still
      # has one, its spreadsheet if that's kept].
      def past
        finished = FinishedConference.newest_first.to_a
        there = Guide.past.reject { _1.id == @conference&.id }
        there.map { |group| [group.name, group.id, finished.find { _1.conference_group_id == group.id }&.sheet] } +
          finished.select { _1.conference_group_id.nil? }.filter_map { |old| [old.name, nil, old.sheet] if old.sheet }
      end

      def turn(open)
        if Conference.current
          ::Radiant::Config[Settings::OPEN] = open.to_s
          flash[:notice] = t("conference_extension.guide.setup.#{open ? "opened" : "closed"}")
        end
        redirect_to admin_conference_setup_path, status: :see_other
      end
    end
  end
end
