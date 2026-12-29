source "https://rubygems.org"

gemspec name: "radiant_conference"

# Radiant on Rails 8 and the extensions this one builds on, from their
# rails8 branches. None is on rubygems.org as a Rails 8 gem yet. To use a
# local checkout of one instead:
# bundle config set --local local.radiant ../radiant
gem "radiant", github: "radiant/radiant", branch: "rails8"
gem "radiant_reader", github: "dsatch/radiant-reader-extension", branch: "rails8"
gem "radiant_layouts", github: "dsatch/radiant-share-layouts-extension", branch: "rails8"
gem "radiant_membership_manager", github: "dsatch/Radiant-membership-manager-extension", branch: "rails8"
# Not needed, but a finished conference's spreadsheet is kept with them.
gem "radiant_clipped", github: "dsatch/radiant-clipped-extension", branch: "rails8"
gem "radiant_downloads", github: "dsatch/radiant-downloads-extension", branch: "rails8"
gem "sqlite3", ">= 2.1"
gem "trilogy" # to test on MySQL

gem "minitest", "~> 5.25"
gem "rake"
gem "haml", "~> 6.3" # draws the old pages, to compare the new ones with
