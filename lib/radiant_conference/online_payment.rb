require "bigdecimal"

module RadiantConference
  # Paying for a conference registration online, through the payment
  # provider the membership manager is set up with
  # (RadiantMembershipManager::OnlinePayments.gateway: radiant_windcave for
  # NZFFA). Ported from ConferenceSubscriptionsController#pay_online and
  # #payment_finished, which called Windcave's PxPay 1.0 directly.
  #
  # The provider is passed in as `gateway`, and its answers only need
  # reference, paid and amount, so this doesn't depend on the membership
  # manager yet.
  module OnlinePayment
    REFERENCE = "ConferenceSubscription"

    # What paying sets on the registration: the amount the provider says
    # was paid, and when.
    Paid = Data.define(:paid_amount, :paid_at)

    module_function

    def reference(subscription_id) = "#{REFERENCE}:#{subscription_id}"

    # The registration a provider's answer is about, or nil if it isn't
    # about one. (The old code took the registration from the return
    # address instead, which a background notification doesn't have.)
    def subscription_id(reference)
      kind, id = reference.to_s.split(":", 2)
      Integer(id, 10) if kind == REFERENCE && id&.match?(/\A\d+\z/)
    end

    # pay_online: sends the member to pay the registration's levy, as
    # before.
    def start(gateway, subscription_id:, levy:, return_url:, notification_url: nil)
      gateway.start(amount: BigDecimal(levy.to_s), reference: reference(subscription_id), return_url:, notification_url:)
    end

    # What to do with a provider's answer:
    #   :pay           record the payment and join the groups.
    #   :already_paid  nothing: a provider may tell the site twice, when
    #                  the member comes back and in a background notice,
    #                  and the old code recorded the payment and joined
    #                  the groups each time.
    #   :not_paid      the payment didn't go through; the old code showed
    #                  the registration form again with an error.
    #   :wrong_amount  the payment went through for a different amount
    #                  from the levy, so the registration isn't marked paid
    #                  and the registrar should look into it (as Dean
    #                  decided; the old code didn't compare them).
    def outcome(result, levy:, already_paid:)
      return :not_paid unless result.paid
      return :already_paid if already_paid
      return :wrong_amount unless BigDecimal(result.amount.to_s) == BigDecimal(levy.to_s)

      :pay
    end

    # The payment as payment_finished recorded it.
    def paid(result, now: Time.now) = Paid.new(paid_amount: BigDecimal(result.amount.to_s), paid_at: now)

    # The groups the member joins once paid: the registration's conference
    # groups, its day options included, as payment_finished chose them,
    # then the partner's day options, each once. groups: id => group;
    # holder: the conference group.
    #
    # The partner isn't a reader, so their options are joined by the
    # member, as when the registrar records a payment. As Dean decided,
    # paying online now joins them too: payment_finished left them out, so
    # an option only the partner chose was missing from the registrar's
    # list and count, which started from the group's readers. Those lists
    # now come from the registrations (RegistrationLists), and the groups
    # are for messages and access. (It also looked for the day options
    # in the return address's parameters, which the payment provider never
    # sends back; the member's options are among the group ids already.)
    def groups_to_join(group_ids, partner_group_ids = [], groups:, holder:)
      (group_ids.to_a + partner_group_ids.to_a).map(&:to_i).uniq
        .select { |id| RegistrationStatus.conference_group?(groups.fetch(id), holder) }
    end
  end
end
