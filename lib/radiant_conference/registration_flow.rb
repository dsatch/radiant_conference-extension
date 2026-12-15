module RadiantConference
  # What the registration pages do, moved from ConferenceSubscriptionsController
  # (new, create, edit, update, destroy and the registrar check) so it can be
  # tested on its own. The pricing it calls is CalculatesConferenceLevy.
  #
  # Records are passed in: the registration (`subscription`), the group
  # finder (`groups`, Group in the app) and the current time. What to do
  # with the reader's groups and where to go next come back as data, for
  # the Rails 8 controller to carry out.
  #
  # Everything is unchanged except who may set what, which Rails 8's strong
  # parameters make the port spell out, limited as decided: see `permitted`.
  module RegistrationFlow
    # The registrars: reader ids listed, comma-separated, in the
    # conference group homepage's registrar_access_reader_ids field
    # (Reader#is_conference_registrar? and require_registrar_access).
    def self.registrar_ids(field_content) = field_content.to_s.split(",").map(&:to_i)
    def self.registrar?(reader_id, field_content) = registrar_ids(field_content).include?(reader_id)

    # new, edit and receipt with a registration id, and update: a member
    # opens their own registration; anyone else needs registrar access
    # (the subscription before_filter).
    def self.may_open?(subscription, current_reader_id:, registrar:)
      subscription.reader_id == current_reader_id || registrar
    end

    # edit: a registration paid online can't be changed, unless the
    # registration's reader is a registrar. The old code asks whether the
    # registration's reader is a registrar, not whether the person editing
    # is, so a registrar is sent back from a member's paid online
    # registration too. Kept as it was.
    def self.editable?(subscription, reader_is_registrar:)
      !(RegistrationStatus.paid_online?(subscription) && !reader_is_registrar)
    end

    # The registration fields each form sets. The old controllers took any
    # field posted (update_attributes(params[:conference_subscription])),
    # so a member could post a paid amount and be marked paid, or another
    # reader's id and change their registration. Rails 8 needs the fields
    # listed, so, as decided on 16 December 2026, these are the ones on each
    # form: the member's
    # (conference_subscriptions/new) and the registrar's
    # (branch_admin/edit_for_conference, which also sets the payment and
    # the member's details).
    MEMBER_FIELDS = %w[reader_id single_or_couple member_name partner_name group_ids notes
                       do_not_publish_contact_details first_conference pickup_from_incoming_flight
                       pickups_from_to_conference payment_method].freeze
    REGISTRAR_FIELDS = (MEMBER_FIELDS + %w[paid_amount paid_at reader_attributes]).freeze

    # The posted fields the person may set, or nil if a member names
    # another reader's registration.
    def self.permitted(fields, current_reader_id:, registrar:)
      fields = fields.to_h.transform_keys(&:to_s)
      return nil if !registrar && fields.key?("reader_id") && fields["reader_id"].to_i != current_reader_id

      fields.slice(*(registrar ? REGISTRAR_FIELDS : MEMBER_FIELDS))
    end

    # What saving a registration does to the reader's groups, and where to
    # go next. leave_conference_groups: first leave every conference group
    # (update and destroy did; create didn't). join: the groups to join,
    # in the old order, a group chosen by both the member and the partner
    # appearing twice as before.
    Saved = Data.define(:leave_conference_groups, :join, :redirect, :notice)

    # create and update, after the posted fields are set on `subscription`
    # (create uses the reader's registration, making one if they have
    # none): works out the levy and the chosen options from `params`,
    # marks it paid if a paid amount was entered or a registrar chose
    # "no-charge", and joins the groups if it's paid. A blank paid amount
    # counts as none; the old code stopped with an error.
    def self.save(subscription, params, groups:, creating:, current_reader_id:, registrar:, now: Time.now)
      CalculatesConferenceLevy.update_subscription_levy_and_group_ids_from_params(subscription, params, groups:)
      if !RegistrationStatus.paid?(subscription) &&
         (subscription.paid_amount.to_i > 0 || (subscription.payment_method == 'no-charge' && registrar))
        subscription.paid_at = now
      end
      paid = RegistrationStatus.paid?(subscription)
      join = paid ? (subscription.group_ids.to_a + subscription.partner_group_ids.to_a).map(&:to_i) : []
      Saved.new(leave_conference_groups: paid && !creating, join:, notice: creating ? nil : :updated,
                redirect: creating ? created_redirect(subscription, paid, current_reader_id) : updated_redirect(subscription, paid, registrar))
    end

    # create: a member goes on to pay, or to their registration if it's
    # paid; a registrar registering someone else goes to all registrations.
    def self.created_redirect(subscription, paid, current_reader_id)
      return :index unless subscription.reader_id == current_reader_id

      paid ? :edit : :pay_online
    end

    # update: on to pay if it's unpaid and to be paid online; otherwise a
    # registrar goes to the conference group's page and a member to their
    # registration.
    def self.updated_redirect(subscription, paid, registrar)
      return :pay_online if !paid && subscription.payment_method == 'online'

      registrar ? :conference_group : :edit
    end
    private_class_method :created_redirect, :updated_redirect
  end
end
