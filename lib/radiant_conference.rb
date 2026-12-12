require "radiant_conference/version"

# The conference extension on its way to Rails 8. For now it holds the
# conference pricing rules, which don't need Radiant or reader; the rest of
# the extension follows once reader is ported.
module RadiantConference
end

require "radiant_conference/calculates_conference_levy"
