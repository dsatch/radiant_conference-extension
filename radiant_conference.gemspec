require_relative "lib/radiant_conference/version"

Gem::Specification.new do |spec|
  spec.name        = "radiant_conference"
  spec.version     = RadiantConference::VERSION
  spec.authors     = [ "Dean Satchell" ]
  spec.homepage    = "https://github.com/dsatch/radiant_conference-extension"
  spec.summary     = "Conference registration for Radiant CMS."
  spec.description = "The NZFFA conference extension, on its way to Rails 8."
  spec.license     = "MIT"

  spec.required_ruby_version = ">= 3.3"

  spec.metadata["homepage_uri"]    = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage

  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    Dir["lib/radiant_conference.rb", "lib/radiant_conference/**/*", "README.md"]
  end

  spec.add_dependency "bigdecimal"

end
