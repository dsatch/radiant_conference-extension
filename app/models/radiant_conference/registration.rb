module RadiantConference
  # A reader's registration for a conference, and their partner's. Its
  # table keeps the old name.
  class Registration < ActiveRecord::Base
    self.table_name = "conference_subscriptions"

    PAYMENT_METHODS = %w[cheque direct-credit credit-card online no-charge].freeze

    # A list of group ids, as the old sites stored it: YAML, some with the
    # ids as text.
    module GroupIds
      module_function

      def dump(ids) = YAML.dump(clean(ids))

      def load(text)
        clean(text.blank? ? [] : YAML.safe_load(text, permitted_classes: [Symbol], aliases: true))
      rescue Psych::Exception
        []
      end

      def clean(ids) = (ids.is_a?(Array) ? ids : []).map(&:to_i).reject(&:zero?)
    end

    # Optional, as before: a deleted reader's registration stays.
    belongs_to :reader, class_name: "RadiantReader::Reader", optional: true

    serialize :group_ids, coder: GroupIds
    serialize :partner_group_ids, coder: GroupIds

    validates :single_or_couple, inclusion: { in: %w[single couple] }
    validates :payment_method, inclusion: { in: PAYMENT_METHODS }, allow_blank: true
    validates :member_name, :partner_name, :pickup_from_incoming_flight, :pickups_from_to_conference, length: { maximum: 255 }

    attr_writer :conference

    # The conference it's for, which may not be the current one.
    def conference = @conference ||= Conference.with_id(conference_group_id)

    def couple? = RegistrationStatus.couple?(self)
    def paid? = RegistrationStatus.paid?(self)
    def paid_online? = RegistrationStatus.paid_online?(self)
    def has_group?(id) = RegistrationStatus.has_group?(self, id)
    def partner_has_group?(id) = RegistrationStatus.partner_has_group?(self, id, **tree)
    def partner_chose?(id) = couple? && partner_group_ids.include?(id)
    def registered_for_groups = RegistrationStatus.registered_for_groups(self, **tree)
    def partner_registered_for_groups = RegistrationStatus.partner_registered_for_groups(self, **tree)
    def day_option_groups = RegistrationStatus.day_option_groups(self, **tree)

    # Puts the reader in these conference groups, and, when `only`, out of
    # any other. Groups they stay in aren't left and joined again.
    def join_groups(ids, only:)
      memberships = RadiantReader::Membership.where(reader_id:, group_id: conference.groups.map(&:id))
      memberships.where.not(group_id: ids).destroy_all if only
      (ids - memberships.pluck(:group_id)).each { |group_id| RadiantReader::Membership.create!(reader_id:, group_id:) }
    end

    private

    def tree = { groups: conference.groups, holder: conference.holder }
  end
end
