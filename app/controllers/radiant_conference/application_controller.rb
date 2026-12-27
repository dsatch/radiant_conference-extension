module RadiantConference
  # What the conference's pages share. They're reader pages, in the
  # reader's layout, and all need a signed-in reader.
  class ApplicationController < RadiantReader::ApplicationController
    helper ConferenceHelper, RadiantMembershipManager::MembershipHelper, RadiantMembershipManager::ReaderLinksHelper
    helper_method :registrar?, :organisation, :rate

    before_action :require_reader
    before_action :expires_now

    private

    def organisation = RadiantMembershipManager.organisation
    def registrar? = !!@conference&.registrar?(current_reader)
    # The prices for whoever the registration is for.
    def rate = @rate ||= Settings.rate(@registration)
    # Registrars can register people whether or not it's open.
    def open_to_me? = Settings.registration_open? || registrar?
    def ct(key, **values) = t("conference_extension.#{key}", **values)
    def details_path = radiant_reader.reader_dashboard_path
    def tree = { groups: @conference.groups, holder: @conference.holder }

    def turn_away(message)
      flash[:error] = message
      redirect_to details_path, status: :see_other
    end

    # Someone turned away from a download is shown a page.
    def login_required(error) = as_page { super }
    def access_denied(error) = as_page { super }

    def as_page
      request.format = :html
      yield
    end

    def send_csv(download)
      send_data CSV.generate { |csv| download[:rows].each { csv << _1 } }, type: "text/csv", filename: download[:filename]
    end

    def send_xls(download)
      book = Spreadsheet::Workbook.new
      sheet = book.create_worksheet(name: "Readers export")
      download[:rows].each_with_index { |row, i| sheet.row(i).replace(row) }
      send_data StringIO.new.binmode.tap { book.write(_1) }.string, type: "application/vnd.ms-excel", filename: download[:filename]
    end

    # The addresses to paste, without the placeholders some members have.
    def addresses(registrants)
      RegistrarPages.email_list(registrants.reject { _1.email.blank? || organisation.placeholder_email?(_1.email) }, **tree)
    end
  end
end
