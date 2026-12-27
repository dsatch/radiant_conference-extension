require "rails/test_helper"

# The registrar's pages, and the admin's fields.
class RegistrarTest < ActionDispatch::IntegrationTest
  include ConferenceSite

  setup do
    settings("membership.own_member_numbers?" => "true")
    @ann.update_columns(membership_id: 1001)
    @bob = person("Bob", "Lee", membership_id: 1002)
    @una = person("Una", "Hill", email: "1003@trees.example.com", membership_id: 1003)
  end

  def registrar_fields(**fields)
    { payment_method: "cheque", paid_amount: "", paid_at: "",
      reader_attributes: { forename: "Ann", surname: "Smith", post_line1: "9 New Road" }, reader_id: @ann.id, **fields }
  end

  test "only registrars open the registrar's pages" do
    registration = registered(@ann)
    sign_in @bob
    ["", ".csv", ".xls", "/invite", "/email"].each do |page|
      get "/conference_subscriptions#{page}"
      assert_redirected_to "/account", page
      assert_equal "You do not have registrar access", flash[:error]
    end
    post "/conference_subscriptions/invite", params: { name: "Smith" }
    assert_redirected_to "/account"
    delete at(registration)
    assert Registration.exists?(registration.id)
    ["", ".csv", ".xls", "/email", "/edit/#{@ann.id}"].each do |page|
      get "/group_admin/#{@conference.id}#{page}"
      assert_match(/must be specified as a conference registrar/, response.body, page)
      assert_equal "text/html", response.media_type
      assert_no_match(/ann@example.nz/, response.body)
    end
  end

  test "another group's group admin pages are still the membership manager's" do
    page = Page.create!(title: "Waikato", slug: "waikato", breadcrumb: "Waikato", status_id: 100, parent: @home)
    PageField.create!(page_id: page.id, name: "secretary_reader_id", content: @bob.id.to_s)
    @other.update!(homepage_id: page.id)
    @bob.groups << @other
    sign_in @bob
    get "/group_admin/#{@other.id}"
    assert_response :success
    assert_equal "radiant_membership_manager/group_admin", controller.controller_path
  end

  test "all registrations: the paid ones, with a row for a partner" do
    registered(@ann, partner: @talks, partner_name: "Pat")
    registered(@bob, paid: false)
    sign_in @rae
    get "/conference_subscriptions"
    assert_select "h2", "All conference registrations (2)"
    assert_select "tbody tr", 2
    assert_select "th", "Tree number"
    assert_select "tbody tr:first-child a[href='/group_admin/#{@trip.id}']", "Field trip"
    assert_select "a[href='/group_admin/#{@conference.id}/edit/#{@ann.id}']"
    get "/group_admin/#{@trip.id}"
    assert_select "h2", "Field trip Registrants (1)"
    get "/group_admin/#{@talks.id}"
    assert_select "tbody td", "Pat"
  end

  test "the downloads" do
    registered(@ann, groups: [@conference, @friday, @saturday, @trip])
    sign_in @rae
    { "/conference_subscriptions" => /All conference subscriptions/, "/group_admin/#{@friday.id}" => /Friday/ }.each do |path, name|
      get "#{path}.csv"
      assert_match name, response.headers["Content-Disposition"]
      row = CSV.parse(response.body, headers: true).first
      assert_equal ["1001", "Ann Smith", "1 Tree Road\nRotorua 3010", "Friday, Field trip, Saturday", "Full"],
                   row.values_at("tree_number", "name", "postal_address", "registered_for", "full_registration")
      get "#{path}.xls"
      sheet = Spreadsheet.open(StringIO.new(response.body)).worksheet(0)
      assert_equal ["Ann Smith", 160], [sheet.row(2)[1], sheet.row(2)[8]]
    end
  end

  test "where members go by their reader id, that's the number shown and searched for" do
    settings("membership.own_member_numbers?" => "false")
    registered(@ann, groups: [@conference, @friday])
    sign_in @rae
    get "/conference_subscriptions"
    assert_select "tbody td", @ann.id.to_s
    assert_select "tbody td", { text: "1001", count: 0 }
    get "/conference_subscriptions.csv"
    assert_equal @ann.id.to_s, CSV.parse(response.body, headers: true).first["tree_number"]
    post "/conference_subscriptions/invite", params: { nzffa_id: @bob.id.to_s }
    assert_redirected_to "/group_admin/#{@conference.id}/edit/#{@bob.id}"
    post "/conference_subscriptions/invite", params: { nzffa_id: "1001" }
    assert_response :ok
  end

  test "the email list leaves out placeholder addresses" do
    [@ann, @una].each { registered(_1) }
    sign_in @rae
    ["/conference_subscriptions/email", "/group_admin/#{@friday.id}/email"].each do |path|
      get path
      assert_equal '"Ann Smith" <ann@example.nz>', css_select("#addresses").text
    end
  end

  test "finding a member: by number, name or email" do
    registered(@ann)
    sign_in @rae
    post "/conference_subscriptions/invite", params: { nzffa_id: "1001" }
    assert_redirected_to "/group_admin/#{@conference.id}/edit/#{@ann.id}"
    post "/conference_subscriptions/invite", params: { name: "smi" }
    assert_equal ["1001", "Ann Smith", "ann@example.nz", "Friday, Field trip", "Edit"], css_select("tbody td").map { _1.text.strip }
    post "/conference_subscriptions/invite", params: { email: "bob@" }
    assert_select "tbody tr", 1
    post "/conference_subscriptions/invite", params: { name: "%" }
    assert_select "tbody tr", 0
    post "/conference_subscriptions/invite", params: { name: { a: 1 } }
    assert_response :success
  end

  test "registering someone, with their payment and details" do
    sign_in @rae
    get "/group_admin/#{@conference.id}/edit/#{@ann.id}"
    assert_response :success
    assert_select "input[name='conference_subscription[reader_attributes][surname]'][value=Smith]"
    assert_select "input[name*=email]", 0
    assert_equal 0, Registration.count
    post "/conference_subscriptions", params: form([@friday], { [@friday, :own] => @trip }, **registrar_fields(paid_amount: "160"))
    assert_redirected_to "/conference_subscriptions"
    assert_equal [160, "cheque", true, "9 New Road"], [mine.paid_amount, mine.payment_method, mine.paid?, @ann.reload.post_line1]
    assert_equal [@friday.id, @trip.id].sort, groups_of(@ann)
  end

  test "changing a registration moves the reader between the conference's groups only" do
    registration = registered(@ann)
    [@friday, @trip, @other].each { @ann.groups << _1 }
    sign_in @rae
    patch at(registration), params: form([@saturday], **registrar_fields(paid_amount: "120", paid_at: registration.paid_at.to_date.iso8601))
    assert_redirected_to "/group_admin/#{@conference.id}"
    assert_equal registration.paid_at.to_i, registration.reload.paid_at.to_i, "the same date keeps its time"
    assert_equal [@saturday.id, @other.id].sort, groups_of(@ann)
  end

  test "no charge counts as paid, and a date can be given or cleared" do
    sign_in @rae
    post "/conference_subscriptions", params: form([@saturday], **registrar_fields(payment_method: "no-charge"))
    assert mine.paid?
    patch at(mine), params: form([@saturday], **registrar_fields(paid_at: "2026-11-03"))
    assert_equal Date.new(2026, 11, 3), mine.paid_at.to_date
    patch at(mine), params: form([@saturday], **registrar_fields)
    assert_not mine.paid?
  end

  test "mistakes come back on the registrar's form, and nothing is saved" do
    sign_in @rae
    post "/conference_subscriptions", params: form([], **registrar_fields(paid_at: "soon", reader_attributes: { post_line1: "9 New Road", surname: "" }))
    assert_response :unprocessable_entity
    assert_select "#errorExplanation li", /isn't a date/
    assert_select "#errorExplanation li", /at least one day/
    assert_select "input[name='conference_subscription[reader_attributes][post_line1]'][value='9 New Road']"
    assert_equal "1 Tree Road", @ann.reload.post_line1
    assert_equal 0, Registration.count
  end

  test "a registrar can't be tricked into changing a reader's email address or groups" do
    sign_in @rae
    post "/conference_subscriptions",
         params: form([@saturday], **registrar_fields(reader_attributes: { email: "x@example.com", password: "x", group_ids: [@other.id], phone: "1" }))
    assert_equal ["ann@example.nz", "1"], [@ann.reload.email, @ann.phone]
    assert_empty groups_of(@ann)
  end

  test "deleting takes the reader out of the conference's groups" do
    registration = registered(@ann)
    [@friday, @trip, @other].each { @ann.groups << _1 }
    sign_in @rae
    delete at(registration)
    assert_redirected_to "/conference_subscriptions"
    assert_equal [0, [@other.id]], [Registration.count, groups_of(@ann)]
  end

  test "a deleted reader's registration isn't listed" do
    registered(@ann)
    registered(@bob)
    Reader.where(id: @bob.id).delete_all
    sign_in @rae
    get "/conference_subscriptions"
    assert_select "tbody tr", 1
  end

  test "a secretary who is a registrar goes on to register the new reader" do
    secretaries = group("Secretaries")
    settings("membership.secretary_group_id" => secretaries.id.to_s)
    [@rae, @bob].each { _1.groups << secretaries }
    { @rae => "/conference_subscriptions/invite/", @bob => "/account/register" }.each do |secretary, path|
      sign_in secretary
      get "/account/register"
      post "/account/register", params: { reader: { forename: "Sam", surname: "Tane", email: "", password: "Pinewood7",
                                                   password_confirmation: "Pinewood7", post_line1: "1 Road", post_city: "Napier", postcode: "4110" },
                                         session[:email_field] => "sam#{secretary.id}@example.nz" }
      assert_redirected_to path
    end
  end

  test "a new reader registered for the conference has the newsletter ticked to begin with" do
    newsletter, secretaries = group("Newsletter"), group("Secretaries")
    settings("membership.newsletter_group_id" => newsletter.id.to_s, "membership.secretary_group_id" => secretaries.id.to_s)
    @rae.groups << secretaries
    sign_in @rae
    get "/conference_subscriptions/invite"
    follow_redirect! while response.redirect?
    link = css_select("a[href*='/account/register'], form[action*='/account/register']").first
    assert link, "the find page links to the registration form"
    get "/account/register"
    assert_select "input[type=checkbox][name*=newsletter][checked]", 1
    [["Sam", true], ["Pat", false]].each do |forename, ticked|
      get "/account/register"
      box = css_select("input[type=checkbox][name*=newsletter]").first
      post "/account/register", params: { reader: { forename:, surname: "Tane", email: "", password: "Pinewood7", password_confirmation: "Pinewood7",
                                                    post_line1: "1 Road", post_city: "Napier", postcode: "4110" },
                                         session[:email_field] => "#{forename.downcase}@example.nz", **(ticked ? { box["name"] => box["value"] } : {}) }
      assert_equal ticked, Reader.find_by!(forename:).group_ids.include?(newsletter.id), forename
    end
  end

  test "an admin sets a conference group's prices on its own page" do
    user("admin", admin: true)
    reset!
    post "/admin/login", params: { username_or_email: "admin", password: "password" }
    get "/admin/readers/groups/#{@trip.id}/edit"
    assert_response :success
    assert_select "input[name='group[conference_price]'][value='20']"
    assert_select "input[name='group[extra_levy]'][value='15']"
    assert_select "input[name='group[day_registration_fee]']", 0
    patch "/admin/readers/groups/#{@trip.id}", params: { group: { extra_levy: "25" } }
    assert_equal 25, @trip.reload.extra_levy
    get "/admin/readers/groups/#{@conference.id}/edit"
    assert_select "input[name='group[day_registration_fee]'][value='40']"
    get "/admin/readers/groups/#{@other.id}/edit"
    assert_select "#conference_prices", 0
  end

  test "the settings are on the reader's settings page, with only top groups to choose" do
    user("admin", admin: true)
    reset!
    post "/admin/login", params: { username_or_email: "admin", password: "password" }
    get "/admin/reader_settings"
    assert_select "#conference_settings", /Conference 2027/
    get "/admin/reader_settings/edit"
    assert_response :success
    assert_equal ["Conference 2027", "Waikato"], css_select("#conference_settings option").map(&:text).reject(&:blank?)
    assert_select "#conference_settings textarea", 1
    # Its Edit opens only this section (Dean, 26 Dec 2026).
    get "/admin/reader_settings/edit", params: { section: "conference" }
    assert_select "form.reader_settings fieldset", 1
    assert_select "#conference_settings textarea", 1
    assert_no_match(/translation missing/i, response.body)
  end
end
