require "radiant_conference/version"

# The conference extension on its way to Rails 8. For now it holds the
# conference pricing rules and the registration downloads, which don't need
# Radiant or reader; the rest of the extension follows once reader is
# ported.
module RadiantConference
end

require "radiant_conference/calculates_conference_levy"
require "radiant_conference/registration_exports"
require "radiant_conference/registration_status"
require "radiant_conference/online_payment"
require "radiant_conference/registration_lists"
require "radiant_conference/registration_flow"
require "radiant_conference/receipt"
require "radiant_conference/registrar_pages"
