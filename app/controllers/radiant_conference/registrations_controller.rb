require "csv"
require "spreadsheet"

module RadiantConference
  # Registering for the conference, paying for it, and the registrar's
  # list of registrations. What each does is RegistrationFlow's,
  # RegistrarPages' and OnlinePayment's.
  class RegistrationsController < ApplicationController
    FROM_PROVIDER = %i[payment_finished payment_notification].freeze
    ONE = %i[edit update destroy receipt pay_online].freeze

    before_action :require_reader, except: FROM_PROVIDER
    # The provider posts its notice from its own server.
    skip_forgery_protection only: :payment_notification
    before_action :load_registration, only: ONE
    before_action :load_conference, except: ONE + FROM_PROVIDER
    before_action :require_registrar, only: RegistrarPages::REGISTRARS_ONLY
    before_action :require_open, only: %i[new create edit update]

    def index
      registrants = RegistrarPages.registered(@conference.registrants, **tree)
      respond_to do |format|
        format.html { @page = RegistrarPages.all(registrants, member_id:, **tree) }
        format.csv { send_csv RegistrationExports.all_csv(registrants, number_column: organisation.member_number_column, holder: @conference.holder, count: RegistrationExports.count(registrants), now: Time.current.to_datetime) }
        format.xls { send_xls RegistrationExports.all_xls(registrants, number_column: organisation.member_number_column, holder: @conference.holder, count: RegistrationExports.count(registrants), now: Time.current) }
      end
    end

    def email = @addresses = addresses(@conference.registrants)

    def invite
      @search = RegistrarPages.search(%i[nzffa_id name email].to_h { [_1, scalar_param(_1)] })
      if @search.member_id
        found = RadiantReader::Reader.find_by_member_number(@search.member_id)
        return redirect_to(edit_conference_member_path(@conference.id, found.id), status: :see_other) if found
      end
      @found = RegistrarPages.found(@search.field && matching(@search), member_id:, **tree)
    end

    def new
      @registration = @conference.registration_for(current_reader)
      return redirect_to(edit_conference_subscription_path(@registration)) if @registration

      @registration = @conference.new_registration(current_reader)
    end

    def edit
      return render(:new) if RegistrationFlow.editable?(@registration, registrar: registrar?)

      turn_away ct("locked")
    end

    # Someone who already has a registration changes that one.
    def create
      reader = registrar? && posted["reader_id"].present? ? RadiantReader::Reader.find(posted["reader_id"]) : current_reader
      reader.with_lock do
        @registration = @conference.registration_for(reader) || @conference.new_registration(reader)
        save_registration
      end
    end

    def update = @registration.with_lock { save_registration }

    # Takes the registration, and the reader's place in its groups.
    def destroy
      Registration.transaction do
        @registration.join_groups([], only: true) if @registration.reader_id
        @registration.destroy!
      end
      flash[:notice] = ct("deleted")
      redirect_back_or_to conference_subscriptions_path, status: :see_other
    end

    def receipt
      return turn_away(ct("no_receipt")) unless Receipt.available?(@registration)

      reader = Registrant.new(@registration.reader, @registration)
      @receipt = Receipt.build(@registration, reader:, member_id: reader.member_number, settings: Settings.receipt,
                                              organisation:, name: helpers.method(:group_name), **tree)
      render layout: false
    end

    def pay_online
      return redirect_to(receipt_conference_subscription_path(@registration)) if @registration.paid?
      return turn_away(ct("nothing_to_pay")) unless @registration.levy.to_i.positive?

      start = OnlinePayment.start(gateway, subscription_id: @registration.id, levy: @registration.levy,
                                           return_url: payment_finished_conference_subscription_url(@registration),
                                           notification_url: payment_notification_conference_subscriptions_url)
      redirect_to start.url, allow_other_host: true
    rescue RadiantMembershipManager::OnlinePayments::NotAvailable
      turn_away ct("no_online_payment")
    end

    def payment_finished
      @outcome = settle
      render :paid
    rescue RadiantMembershipManager::OnlinePayments::NotAvailable, ActiveRecord::RecordNotFound
      head :not_found
    end

    def payment_notification
      settle
      head :ok
    rescue RadiantMembershipManager::OnlinePayments::NotAvailable, ActiveRecord::RecordNotFound
      head :not_found
    end

    private

    def gateway = RadiantMembershipManager::OnlinePayments.gateway
    def member_id = :member_number.to_proc

    def load_conference
      @conference = Conference.current
      turn_away ct("no_conference") unless @conference
    end

    # A member's own registration, or anyone's for a registrar.
    def load_registration
      @registration = Registration.find_by(id: params[:id])
      @conference = @registration&.conference
      return if @conference && RegistrationFlow.may_open?(@registration, current_reader_id: current_reader.id, registrar: registrar?)

      turn_away RegistrarPages::DENIED
    end

    def require_registrar
      turn_away RegistrarPages::DENIED unless registrar?
    end

    # What someone has booked can still be paid for once it's closed.
    def require_open
      turn_away ct("closed") unless open_to_me? || @registration&.paid?
    end

    def matching(search)
      term = "%#{RadiantReader::Reader.sanitize_sql_like(search.term)}%"
      readers = RadiantReader::Reader.all
      found = if search.field == :email then readers.where("email LIKE ?", term)
              else readers.where("surname LIKE :term OR forename LIKE :term", term:)
              end
      @conference.registrants_among(found.order(:id).to_a)
    end

    def posted
      return {} unless params[:conference_subscription].respond_to?(:permit)

      @posted ||= params[:conference_subscription]
                        .permit(*(RegistrationFlow::REGISTRAR_FIELDS - %w[group_ids reader_attributes]), group_ids: [],
                                reader_attributes: RadiantMembershipManager::GroupAdmin::FIELDS).to_h
    end

    # Saves what was posted, joins the groups once it's paid, and goes on.
    def save_registration
      fields = RegistrationFlow.permitted(posted, subscription: @registration, current_reader_id: current_reader.id, registrar: registrar?)
      return turn_away(RegistrationFlow.editable?(@registration, registrar: registrar?) ? RegistrarPages::DENIED : ct("locked")) if fields.nil?

      creating = @registration.new_record?
      assign(fields)
      choose_groups(fields)
      return refuse unless problems.empty?

      saved = nil
      Registration.transaction do
        @reader_changes&.save!(validate: false)
        saved = RegistrationFlow.save(@registration, @choices.option_params, groups: @conference.finder(rate), creating:,
                                      current_reader_id: current_reader.id, registrar: registrar?, now: Time.current,
                                      extras: { member: @choices.member_extras, partner: @choices.partner_extras })
        @registration.save!
        @registration.join_groups(saved.join, only: true) if @registration.paid?
      end
      flash[:notice] = ct("updated") if saved.notice
      redirect_to next_page(saved.redirect), status: :see_other
    end

    def assign(fields)
      @registration.assign_attributes(fields.except("reader_id", "group_ids", "reader_attributes", "paid_at", "payment_method", "paid_amount"))
      if registrar?
        @registration.payment_method = fields["payment_method"] if fields.key?("payment_method")
        @registration.paid_amount = fields["paid_amount"].to_i if fields.key?("paid_amount")
        @registration.payment_method ||= "online" if @registration.new_record?
        assign_paid_at(fields["paid_at"]) if fields.key?("paid_at")
        assign_reader(fields["reader_attributes"]) if fields["reader_attributes"]
      elsif !@registration.paid?
        @registration.payment_method = "online"
      end
    end

    # The form gives a date: a payment on that date already keeps its time.
    def assign_paid_at(value)
      date = Date.iso8601(value.to_s) if value.present?
      @registration.paid_at = date&.in_time_zone unless date && @registration.paid_at&.to_date == date
    rescue Date::Error
      @bad_date = ct("bad_date")
    end

    # Only what's changed is checked, as on the group admin pages, so an
    # old record with a gap can still be registered.
    def assign_reader(fields)
      @reader_changes = @registration.reader
      @reader_changes.assign_attributes(fields)
      changed = @reader_changes.changed
      @reader_changes.valid?
      @reader_problems = @reader_changes.errors.select { changed.include?(_1.attribute.to_s) }.map(&:full_message)
    end

    def choose_groups(fields)
      @choices = PostedChoices.new(params.to_unsafe_h.select { |key, value| key.start_with?("conference_day_") && value.is_a?(String) }.merge("group_ids" => fields["group_ids"], "partner_extras" => partner_extras),
                                   couple: @registration.couple?, by_day: Settings.book_by_day?, **tree)
      @registration.group_ids = @choices.group_ids
    end

    def partner_extras = Array(params[:conference_partner_extras]).grep(String)

    def problems
      @problems ||= begin
        @registration.valid?
        [*@bad_date, *@registration.errors.full_messages, *@reader_problems,
         *@choices.errors.map { |problem, day| ct(problem, day: day && helpers.group_name(day)) }]
      end
    end

    # The form again, as it was filled in.
    def refuse
      options = @choices.option_params.partition { |name, _| name.end_with?("_partner_option") }
      @registration.partner_group_ids, chosen = options.map { |pairs| pairs.map { _2.to_i } }
      @registration.group_ids += chosen + @choices.member_extras
      @registration.partner_group_ids += @choices.partner_extras
      registrar_form = registrar? && posted.key?("reader_attributes")
      render registrar_form ? "radiant_conference/groups/edit" : :new, status: :unprocessable_entity
    end

    def next_page(name)
      case name
      when :index then conference_subscriptions_path
      when :pay_online then pay_online_conference_subscription_path(@registration)
      when :conference_group
        Conference.current&.id == @conference.id ? conference_group_path(@conference.id) : conference_subscriptions_path
      else edit_conference_subscription_path(@registration)
      end
    end

    # What the provider says, for the registration it names. Locked, so
    # the member's return and the provider's notice can't both pay it.
    def settle
      result = gateway.result(params.to_unsafe_h)
      @registration = Registration.find(OnlinePayment.subscription_id(result.reference) || raise(ActiveRecord::RecordNotFound))
      @conference = @registration.conference || raise(ActiveRecord::RecordNotFound)
      outcome = @registration.with_lock do
        OnlinePayment.outcome(result, levy: @registration.levy.to_i, already_paid: @registration.paid?).tap do |found|
          record_payment(result) if found == :pay
        end
      end
      if outcome == :wrong_amount
        Rails.logger.error("Conference registration #{@registration.id}: paid #{result.amount} online, but the levy is #{@registration.levy}; not marked paid")
      end
      outcome
    end

    def record_payment(result)
      @registration.update!(payment_method: "online", **OnlinePayment.paid(result, now: Time.current).to_h)
      ids = (@registration.group_ids + @registration.partner_group_ids).select { @conference.group(_1) }
      @registration.join_groups(OnlinePayment.groups_to_join(ids, groups: @conference.groups.index_by(&:id), holder: @conference.holder), only: false)
    end
  end
end
