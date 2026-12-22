require "radiant/extension"

module RadiantConference
  # The conference as a Radiant extension (Rails engine), on top of the
  # reader extension's groups and the membership manager.
  class Engine < Rails::Engine
    include Radiant::Extension
    isolate_namespace RadiantConference

    extension_name "Conference"
    description    "Conference registration for a site's members, with online payment."
    version        RadiantConference::VERSION
    url            "https://github.com/dsatch/radiant_conference-extension"

    # Ahead of the membership manager's, as the branch admin pages of a
    # conference's groups are the conference's own (config/routes.rb).
    initializer "radiant_conference.routes", before: "radiant_membership_manager.routes" do |app|
      app.routes.prepend { mount RadiantConference::Engine, at: "/", as: :radiant_conference }
    end

    # Where the conference reaches into other extensions' classes, all
    # listed here: its status is on the member's details page, its prices
    # on a group's edit page and its settings on the reader's; and a
    # secretary who is a registrar goes on to register a new reader for it.
    REGIONS = [
      [:account, :membership_details, :main, "radiant_conference/registrations/status", {}],
      [:group, :edit, :form, "radiant_conference/admin/groups/prices", { after: "edit_group" }],
      [:reader_configuration, :show, :settings, "radiant_conference/admin/reader_configuration/show", {}],
      [:reader_configuration, :edit, :form, "radiant_conference/admin/reader_configuration/edit", {}]
    ].freeze

    config.to_prepare do
      Settings.register
      Engine.add_regions
      RadiantReader::Admin::ReaderConfigurationController.helper(SettingsHelper)
      RadiantMembershipManager::MembershipController.helper(ConferenceHelper)
      RadiantMembershipManager.next_for_secretary = ->(secretary) { Conference.current&.invite_path(secretary) }
    end

    def self.add_regions(admin = ::Radiant::AdminUI.instance)
      RadiantReader::Regions.install(admin)
      REGIONS.each do |set, view, region, partial, options|
        regions = admin.public_send(set).public_send(view)
        regions.add(region, partial, options) unless regions[region].include?(partial)
      end
    end
  end
end
