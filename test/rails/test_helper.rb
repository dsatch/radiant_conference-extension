# Boots Radiant, from the radiant gem, with the reader, the membership
# manager and this extension loaded, on an empty database in a temporary
# folder.
require "tmpdir"
require "fileutils"
require "minitest"
ENV["RAILS_ENV"] = "test"
DATABASE_DIR = Dir.mktmpdir("radiant_conference_test")
# Not at_exit: that comes before the tests when Minitest is already loaded.
Minitest.after_run { FileUtils.remove_entry(DATABASE_DIR) }
# On MySQL instead, if TEST_DATABASE_URL names an empty database.
ENV["DATABASE_URL"] = ENV["TEST_DATABASE_URL"] || "sqlite3:#{DATABASE_DIR}/test.sqlite3"

radiant = Gem.loaded_specs.fetch("radiant").full_gem_path
require File.join(radiant, "config/environment")

# Radiant's tables, then each extension's.
ActiveRecord.maintain_test_schema = false
ActiveRecord::Schema.verbose = false
ActiveRecord::Migration.verbose = false
load File.join(radiant, "db/schema.rb")
schema_migrations = ActiveRecord::SchemaMigration.new(ActiveRecord::Base.connection_pool)
[RadiantReader::Engine, RadiantMembershipManager::Engine, RadiantClipped::Engine, RadiantDownloads::Engine, RadiantConference::Engine].each do |engine|
  migrations = ActiveRecord::MigrationContext.new(engine.root.join("db/migrate").to_s)
  migrations.migrations.each { schema_migrations.delete_version(_1.version.to_s) }
  migrations.migrate
end
ActiveRecord::Encryption.configure(primary_key: "test" * 8, deterministic_key: "test" * 8, key_derivation_salt: "test" * 8)

require "rails/test_help"

# Radiant keeps its settings in the cache, and a file in its own tmp folder
# to say when they change. Test runs at the same time would share both.
Rails.cache = ActiveSupport::Cache::MemoryStore.new
Radiant::Config.define_singleton_method(:cache_path) { DATABASE_DIR }
ActiveSupport::TestCase.setup { Radiant::Config.initialize_cache }

# Files go in the temporary folder too, not in the radiant gem's.
ActiveStorage::Blob.services = ActiveStorage::Service::Registry.new({ test: { service: "Disk", root: "#{DATABASE_DIR}/storage" } })
ActiveStorage::Blob.service = ActiveStorage::Blob.services.fetch(:test)

# The tests register people at once, and from one address.
RadiantReader::RegistrationLimits.enabled = false if defined?(RadiantReader::RegistrationLimits)

# Errors raise in the tests, rather than giving an error page.
Rails.application.env_config["action_dispatch.show_exceptions"] = :rescuable

require_relative "conference_site"
