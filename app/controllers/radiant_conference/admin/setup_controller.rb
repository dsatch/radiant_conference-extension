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
      end

      def open = turn(true)
      def close = turn(false)

      private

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
