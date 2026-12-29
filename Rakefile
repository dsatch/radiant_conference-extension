require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "test" << "lib"
  t.test_files = FileList["test/**/*_test.rb"] - ["test/rails/migration_test.rb"]
  t.warning = false
end

# Apart from the others, since MySQL can't roll back a change to a table.
Rake::TestTask.new("test:migration") do |t|
  t.libs << "test" << "lib"
  t.pattern = "test/rails/migration_test.rb"
  t.warning = false
end

task default: [:test, "test:migration"]
