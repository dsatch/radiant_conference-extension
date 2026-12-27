require "csv"
require "spreadsheet"

module RadiantConference
  # The group admin pages of the conference's groups, for its registrars:
  # who is registered for a group, and a member's registration.
  class GroupsController < ApplicationController
    before_action :load_group

    def index
      readers = RegistrationLists.readers_in(@conference.registrants, @group, **tree)
      respond_to do |format|
        format.html { @page = RegistrarPages.group(readers, @group, member_id: :member_number.to_proc, **tree) }
        format.csv { send_csv RegistrationExports.group_csv(readers, number_column: organisation.member_number_column, group: @group, holder: @conference.holder, now: Time.current.to_datetime) }
        format.xls do
          send_xls RegistrationExports.group_xls(readers, number_column: organisation.member_number_column, group: @group, holder: @conference.holder, now: Time.current,
                                                          count: RegistrationLists.count(readers, @group, **tree))
        end
      end
    end

    def email
      @addresses = addresses(RegistrationLists.readers_in(@conference.registrants, @group, **tree))
      render "radiant_conference/registrations/email"
    end

    def edit
      reader = RadiantReader::Reader.find(params[:reader_id])
      @registration = @conference.registration_for(reader) || @conference.new_registration(reader)
    end

    private

    def load_group
      @conference = Conference.current
      @group = @conference.group(params[:group_id])
      return if registrar?

      raise RadiantReader::ReaderError::AccessDenied, ct("registrars_only")
    end
  end
end
