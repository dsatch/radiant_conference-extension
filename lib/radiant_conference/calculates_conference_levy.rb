module RadiantConference
  # The conference pricing rules, moved unchanged from
  # ConferenceSubscriptionsController#update_subscription_levy_and_group_ids_from_params
  # so they can be tested on their own.
  #
  # The only change: Group is passed in as `groups` instead of named, so the
  # rules don't need Rails to run. In the app, pass Group itself; it
  # provides find and conference_groups_holder.
  module CalculatesConferenceLevy
    def self.update_subscription_levy_and_group_ids_from_params(subscription, params, groups:)
      subscription.levy = 0
      option_group_ids = []
      partner_option_group_ids = []
      subscription.group_ids.to_a.map(&:to_i).each do |id|
        group = groups.find(id)
        unless !group.is_conference_group?
          subscription.levy += group.conference_price.to_i
          if subscription.single_or_couple == 'couple'
            subscription.levy += group.conference_price.to_i
          end
          # look for day options
          if oid = params["conference_day_#{id}_option"]
            group = groups.find(oid)
            subscription.levy += group.conference_price.to_i
            option_group_ids << oid.to_i
          end
          # look for day options for partner if applicable
          if subscription.couple? && pid = params["conference_day_#{id}_partner_option"]
            group = groups.find(pid)
            subscription.levy += group.conference_price.to_i
            partner_option_group_ids << pid.to_i
          end
        end
      end
      subscription.group_ids.to_a.concat option_group_ids
      subscription.partner_group_ids = partner_option_group_ids

      if subscription.group_ids.to_a.map(&:to_i).include?(groups.conference_groups_holder.id) and groups.conference_groups_holder.conference_price.to_i > 0
        subscription.levy = groups.conference_groups_holder.conference_price.to_i
        subscription.levy *= 2 if subscription.couple?
        # After taking 'full conference' price, check for extra levy in day options
        subscription.levy += groups.find(subscription.group_ids).map(&:extra_levy).compact.sum
        # .. same for partner
        if subscription.couple?
          subscription.levy += groups.find(subscription.partner_group_ids).map(&:extra_levy).compact.sum
        end
      else
        # Also check the 'full conference' group for a day registration levy (even though it is not checked)
        subscription.levy += groups.conference_groups_holder.day_registration_fee.to_i
        subscription.levy += groups.conference_groups_holder.day_registration_fee.to_i if subscription.couple?
        # Check for day_registration_fees
        subscription.levy += groups.find(subscription.group_ids).map(&:day_registration_fee).compact.sum
        # Check for day_registration_fees for partner
        subscription.levy += groups.find(subscription.partner_group_ids).map(&:day_registration_fee).compact.sum
      end
      subscription.save
    end
  end
end
