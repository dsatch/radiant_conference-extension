module RadiantConference
  module Admin
    # Finishing the current conference, or removing one from before
    # (Finish). Administrators only.
    class FinishController < ::ApplicationController
      include RadiantReader::AdminPages
      helper ConferenceHelper, GuideHelper

      before_action :find_conference

      def show = @finish = Finish.new(@conference)

      def create
        @finish = Finish.new(@conference, groups: params[:groups].to_s, pages: params[:pages].to_s, typed: params[:typed].to_s,
                                          page_ids: Array(params[:page_ids]).grep(String), downloaded: params[:downloaded] == "1")
        current, name = @finish.current?, @conference.name
        saves = @finish.needs_sheet? && SheetStore.available?
        @problems = @finish.finish!
        return render(:show, status: :unprocessable_entity) if @problems.any?

        flash[:notice] = t("conference_extension.finish.#{current ? "done" : "removed"}#{"_sheet" if saves}", name:)
        redirect_to admin_conference_setup_path, status: :see_other
      end

      # As it would be saved now.
      def spreadsheet
        sheet = FinalSheet.new(@conference)
        send_data sheet.bytes, type: "application/vnd.ms-excel", filename: sheet.filename
      end

      private

      # The current one, or one the page lists.
      def find_conference
        id = params[:group_id].to_i
        raise ActiveRecord::RecordNotFound unless id == Conference.current&.id || Guide.past.any? { _1.id == id }

        @conference = Conference.with_id(id)
      end
    end
  end
end
