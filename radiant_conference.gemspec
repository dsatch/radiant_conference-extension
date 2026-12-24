require_relative "lib/radiant_conference/version"

Gem::Specification.new do |spec|
  spec.name        = "radiant_conference"
  spec.version     = RadiantConference::VERSION
  spec.authors     = [ "Benny Degezelle", "Dean Satchell" ]
  spec.homepage    = "https://github.com/dsatch/radiant_conference-extension"
  spec.summary     = "Conference registration for Radiant CMS."
  spec.description = "Members register for a conference, its days and options, and pay online."
  spec.license     = "MIT"

  spec.required_ruby_version = ">= 3.3"

  spec.metadata["homepage_uri"]    = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage

  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    Dir["{app,config,db}/**/*", "lib/radiant_conference.rb", "lib/radiant_conference/**/*", "LICENSE", "README.md"]
  end

  # Its readers, groups, settings, group admin and online payments.
  spec.add_dependency "radiant_membership_manager"
  spec.add_dependency "bigdecimal"
  spec.add_dependency "csv"
  spec.add_dependency "spreadsheet", "~> 1.3"
end
