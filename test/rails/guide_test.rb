require "rails/test_helper"

# The guided setup (Readers → Conference): a question at a time, and
# nothing made until the end.
class GuideTest < ActionDispatch::IntegrationTest
  include ConferenceSite

  PATH = "/admin/readers/conference".freeze
  Group = RadiantReader::Group
  Answers = RadiantConference::GuideAnswers

  setup do
    user("admin", admin: true)
    reset!
    post "/admin/login", params: { username_or_email: "admin", password: "password" }
  end

  def answer(question, go: "next", **params)
    put "#{PATH}/guide/#{question}", params: { go:, **params }
  end

  def start(mode, **more) = post("#{PATH}/guide/start", params: { mode:, **more })
  def answers = Answers.current.answers
  def day(name) = answers["days"].find { _1["name"] == name } || flunk("no day #{name}: #{answers["days"]}")
  def rows(*rows) = rows.each_with_index.to_h { |row, i| [i.to_s, row] }
  def made(name) = Group.find_by!(name:)
  def create = post("#{PATH}/guide/create")

  # A new conference, up to the check: Friday and Saturday have dates for
  # names, and a dinner is added.
  def answer_everything(booking: "both", early: "yes", outside: "no", **pages)
    start "new"
    answer "about", name: "Conference 2028", starts: "2028-03-10", ends: "2028-03-11", venue: "Town hall", description: "Trees & more"
    days = answers["days"].map { |d| { key: d["key"], name: ["Friday 10 March", "Saturday 11 March"][d["auto"]] } }
    answer "days", days: rows(*days, { name: "Dinner" }, { name: "" })
    keys = answers["days"].map { _1["key"] }
    answer "choices", days: rows({ key: keys[0], kind: "one", more: "Field trip\nTalks\n" }, { key: keys[1], kind: "any", more: "Soils\nPests" }, { key: keys[2], kind: "none", optout: "yes" })
    answer "booking", booking:, early_bird: early, early_until: "2028-02-01", non_members: outside
    prices = [{ key: keys[0], price: "100", early: "90", included: "yes", options: rows({ price: "20", included: "no" }, { price: "" }) },
              { key: keys[1], price: "80", included: "yes", options: rows({ price: "10", included: "part", part: "5" }, { price: "10", included: "yes" }) },
              { key: keys[2], price: "50", included: "no" }]
    answer "prices", full: { price: "$300", early: "250", outside: "350" }, fee: "40", days: rows(*prices)
    answer "registrars", registrars: ["Rae Jones (#{@rae.id})", "ann@example.nz", ""]
    answer "form", flight: "yes", own_receipt: "yes", receipt_name: "North Branch", receipt_tax_number: "99-1"
    answer "pages", home: "make", registrar_page: "yes", day_pages: "no", publish: "no", **pages
  end

  test "only administrators can open it" do
    user("writer", designer: true)
    reset!
    post "/admin/login", params: { username_or_email: "writer", password: "password" }
    ["", "/guide/about", "/guide/find-readers?q=rae"].each do |path|
      get "#{PATH}#{path}"
      assert_redirected_to "/admin/pages"
    end
    start "new"
    assert_equal 0, Answers.count
  end

  test "a new conference: nothing is made until the end, then its groups, pages and settings" do
    groups = Group.count
    pages = Page.count
    answer_everything
    assert_redirected_to "#{PATH}/guide/check"
    assert_equal [groups, pages], [Group.count, Page.count]
    get "#{PATH}/guide/check"
    assert_response :success
    assert_no_match(/translation missing/i, response.body)
    assert_select "#guide_check_choices li", /Field trip, \$20, on top of the full conference/
    # Both days are covered, and the dinner's $50 isn't.
    assert_select "#sample_price td", "$350"
    assert_select "#sample_price td", "$700", "each of a couple pays for the dinner"
    assert_select "#sample_price td", "$140", "a day and the fee"
    assert_select "#sample_early td", "$300"

    create
    assert_redirected_to PATH
    top = made("Conference 2028")
    assert_equal [nil, 300, 250, nil, 40, "Trees & more"], [top.parent_id, top.conference_price, top.early_bird_price, top.non_member_price, top.day_registration_fee, top.description]
    days = top.children.to_a
    assert_equal ["Friday 10 March", "Saturday 11 March", "Dinner"], days.map(&:name)
    assert_equal [[100, 90, nil], [80, nil, nil], [50, nil, nil]], days.map { [_1.conference_price, _1.early_bird_price, _1.extra_levy] }
    trip, talks = days[0].children.to_a
    assert_equal [["Field trip (Conference 2028)", 20, 20], ["Talks (Conference 2028)", nil, nil]], [trip, talks].map { [_1.name, _1.conference_price, _1.extra_levy] },
                 "the names are taken by the other conference's"
    attending, away = days[1].children.to_a
    assert_equal ["Attending Saturday 11 March", "Not attending Saturday 11 March"], [attending.name, away.name]
    assert_equal [["Soils", 10, 5], ["Pests", 10, nil]], attending.children.map { [_1.name, _1.conference_price, _1.extra_levy] }
    assert_equal [["Attending Dinner", 50], ["Not attending Dinner", nil]], days[2].children.map { [_1.name, _1.extra_levy] }, "only those who come pay for it"

    config = Radiant::Config
    assert_equal [top.id.to_s, false, true, "2028-02-01", false, true, "North Branch"],
                 %w[root_group_id registration_open? book_by_day? early_bird_until non_member_prices? ask_flight_info_for_pickup receipt_name].map { config["conference.#{_1}"] }
    home = top.homepage
    assert_equal ["conference-2028", @home.id, 1], [home.slug, home.parent_id, home.status_id]
    assert_equal ["#{@rae.id}, #{@ann.id}", "2028-03-10", "Town hall"], %w[registrar_access_reader_ids conference_starts conference_venue].map { home.field(_1).content }
    assert_equal ["Conference registrar"], home.children.map(&:title)
    assert_equal 0, Answers.count
    assert RadiantConference::Conference.current.registrar?(@rae)
  end

  test "the page it makes shows the programme and prices, and follows the groups" do
    answer_everything(outside: "no", publish: "yes")
    create
    top = made("Conference 2028")
    get "/conference-2028/"
    assert_response :success
    assert_match(/Trees &amp; more/, response.body)
    assert_match(/10 to 11 March 2028/, response.body)
    assert_select ".conference_programme > li", 3
    assert_select ".conference_programme li", /Field trip/
    assert_select ".conference_programme li", /Soils/
    assert_no_match(/attending/i, response.body)
    assert_no_match(/Field trip \(/, response.body)
    assert_select ".conference_prices tr", /Full conference\s*\$300\s*\$250/
    assert_match(/isn't open/, response.body)
    post "#{PATH}/open"
    top.children.first.update!(conference_price: 111)
    get "/conference-2028/"
    assert_select "a[href='/conference_subscriptions/new']"
    assert_select ".conference_prices", /\$111/
    get "/conference-2028/registrar/"
    assert_select "a[href='/group_admin/#{top.id}']", "Conference 2028"
    assert_select "a[href='/group_admin/#{top.children.first.children.first.id}']", "Field trip"
    # When the next one takes its place, this page still shows its own.
    settings("conference.root_group_id" => @conference.id.to_s)
    get "/conference-2028/"
    assert_select ".conference_prices", /\$111/
    assert_select "a[href='/conference_subscriptions/new']", 0
  end

  test "a page for each day, that only its people can open" do
    answer_everything(day_pages: "yes", publish: "yes")
    create
    friday = made("Friday 10 March")
    assert_equal ["Friday 10 March", [friday]], [friday.homepage.title, friday.homepage.groups.to_a]
    reset!
    get friday.homepage.path
    assert_redirected_to %r{/account/login}
    RadiantReader::Membership.create!(reader_id: @ann.id, group_id: friday.id)
    sign_in @ann
    get friday.homepage.path
    assert_response :success
  end

  test "the full conference only: just what each choice adds" do
    answer_everything(booking: "full", early: "no")
    assert_redirected_to "#{PATH}/guide/check"
    get "#{PATH}/guide/prices"
    assert_select "input[name='fee']", 0
    assert_select "select", 0
    create
    assert_equal false, Radiant::Config["conference.book_by_day?"]
    assert_equal [20, 20], made("Field trip (Conference 2028)").then { [_1.conference_price, _1.extra_levy] }
  end

  test "it says what's wrong, and keeps what was typed" do
    start "new"
    answer "about", name: "", starts: "2028-03-10", ends: "2028-03-01"
    assert_response :unprocessable_entity
    assert_select "#guide_problems p", 2
    answer "about", name: "Waikato", starts: "soon"
    assert_select "#guide_problems p", /already a group called Waikato/
    assert_select "input[name=starts][value=soon]"
    get "#{PATH}/guide/prices"
    assert_redirected_to "#{PATH}/guide/about"
    answer "about", name: "Next one", starts: "", ends: ""
    answer "days", days: rows({ name: "Lunch" }, { name: "lunch" })
    assert_select "#guide_problems p", "Lunch is there twice."
    answer "days", days: rows({ key: answers["days"][0]["key"], name: "Lunch" }, { key: answers["days"][1]["key"], name: "" })
    assert_equal ["Lunch"], answers["days"].map { _1["name"] }
    answer "choices", days: rows({ key: day("Lunch")["key"], kind: "one", more: "Soup" })
    assert_select "#guide_problems p", "Lunch: list the choices."
    answer "choices", days: rows({ key: day("Lunch")["key"], kind: "one", more: "Pie", options: rows({ name: "Soup" }) })
    answer "booking", booking: "both", early_bird: "yes", early_until: "", non_members: "yes"
    assert_select "#guide_problems p", 2
    answer "booking", booking: "both", early_bird: "no", non_members: "no"
    answer "prices", full: { price: "10.50" }
    assert_select "#guide_problems p", /whole dollars/
    answer "prices", full: { price: "0" }
    answer "registrars", registrars: ["Nobody"]
    assert_select "#guide_problems p", /Nobody isn't someone/
    answer "registrars", registrars: ["rae jones"]
    answer "form", flight: "no", own_receipt: "no"
    answer "pages", home: "use", path: "/nowhere/"
    assert_select "#guide_problems p", "There's no page at /nowhere/"
    get "#{PATH}/guide/check"
    assert_redirected_to "#{PATH}/guide/pages"
  end

  test "odd posts aren't errors" do
    start "new"
    answer "about", name: "Next one"
    answer "days", days: "x"
    answer "days", days: rows({ name: "Lunch" })
    answer "choices", days: { "0" => "x" }
    answer "prices", full: "x", days: ["y"]
    answer "registrars", registrars: { "0" => "x" }
    assert_includes [302, 303, 422], response.status
    start "other"
    assert_response :not_found
    get "#{PATH}/guide/nothing"
    assert_response :not_found
  end

  test "changing a conference saves only what's changed" do
    registered(@ann)
    start "change"
    get "#{PATH}/guide/check"
    assert_response :success, response.body[0, 300]
    assert_select "#guide_create button.next", 0, "nothing to save"
    assert_equal [["Friday", "one", %w[Field\ trip Talks]], ["Saturday", "none", []]], answers["days"].map { |d| [d["name"], d["kind"], d["options"].map { _1["name"] }] }
    assert_equal ["part", "15"], day("Friday")["options"][0].values_at("included", "part")
    # Changed elsewhere in the meantime, which stays.
    @saturday.update!(description: "Bring boots")
    answer "days", days: rows({ key: day("Saturday")["key"], name: "Saturday walk" }, { key: day("Friday")["key"], name: "Friday" }, { name: "Sunday" })
    answer "prices", full: { price: "320" }, fee: "40", days: rows({ key: day("Friday")["key"], options: rows({ price: "25" }) }, { key: day("Sunday")["key"], price: "30", included: "yes" })
    answer "choices", days: rows({ key: day("Friday")["key"], more: "Museum" })
    get "#{PATH}/guide/check"
    assert_select "#guide_registered", /One person has registered/
    assert_select "#guide_check_prices li", /Field trip: price \$25 \(now \$20\)/
    assert_select "#guide_check_days li", 2
    create
    assert_redirected_to PATH
    assert_equal ["Saturday walk", "Friday", "Sunday"], @conference.reload.children.map(&:name)
    assert_equal [320, "Bring boots", 25, 15], [@conference.conference_price, @saturday.reload.description, @trip.reload.conference_price, @trip.extra_levy]
    assert_equal ["Field trip", "Talks", "Museum"], @friday.children.map(&:name)
    assert Radiant::Config["conference.registration_open?"], "an open one stays open"
    assert_equal "999, #{@rae.id}", @home.field("registrar_access_reader_ids").content
    assert_equal 160, mine.levy
  end

  test "renaming a conference renames the groups named after it" do
    answer_everything
    create
    start "change"
    answer "about", name: "Conference 2028, Taupo", starts: "2028-03-10", ends: "2028-03-11"
    create
    assert made("Field trip (Conference 2028, Taupo)")
    start "change"
    assert_equal "Field trip", answers["days"][0]["options"][0]["name"]
  end

  test "a day's extra is on Attending, and stays there when it's changed" do
    answer_everything(outside: "no", publish: "yes")
    answer "prices", days: rows({ key: day("Saturday 11 March")["key"], price: "80", included: "part", part: "30" })
    create
    saturday = made("Saturday 11 March")
    assert_equal [nil, 30], [saturday.extra_levy, made("Attending Saturday 11 March").extra_levy]
    get "/conference-2028/"
    assert_select ".conference_prices tr", /\ASaturday 11 March, added to the full conference\s*\$30/
    assert_select ".conference_prices tr", /\ADinner, added to the full conference\s*\$50/

    start "change"
    assert_equal ["any", "part", "30", false], day("Saturday 11 March").values_at("kind", "included", "part", "levied")
    get "#{PATH}/guide/check"
    assert_select "#guide_create button.next", 0
    # Everything: 300, 30 for Saturday and 50 for the dinner's own choice.
    assert_select "#sample_price td", "$330"
    answer "prices", days: rows({ key: day("Saturday 11 March")["key"], part: "35" })
    get "#{PATH}/guide/check"
    assert_select "#guide_check_prices li", 1
    create
    assert_equal [nil, 35, "Attending Saturday 11 March"], [saturday.reload.extra_levy, *made("Attending Saturday 11 March").attributes.values_at("extra_levy", "name")]

    post "#{PATH}/open"
    sign_in @ann
    get "/conference_subscriptions/new"
    assert_select "#group_#{made("Attending Dinner").id} .with_full", "$50 with the full conference"
    # A couple at everything, one of them not at the dinner.
    choose = ->(name) { made(name) }
    post "/conference_subscriptions", params: form([made("Conference 2028"), *made("Conference 2028").children],
      { [made("Friday 10 March"), :own] => choose["Talks (Conference 2028)"], [made("Friday 10 March"), :partner] => choose["Talks (Conference 2028)"],
        [saturday, :own] => choose["Attending Saturday 11 March"], [saturday, :partner] => choose["Attending Saturday 11 March"],
        [made("Dinner"), :own] => choose["Attending Dinner"], [made("Dinner"), :partner] => choose["Not attending Dinner"] },
      single_or_couple: "couple", partner_name: "Pat", member_name: "Ann")
    assert_equal 2 * 250 + 2 * 35 + 50, mine.levy, "at the early-bird price"
  end

  test "a day that already had its own extra keeps it, with how it's charged" do
    @saturday.update!(extra_levy: 40)
    start "change"
    get "#{PATH}/guide/prices"
    assert_select ".day_prices .note", 1
    assert_select "#sample_price td", "$340"
    assert_select "#sample_price td", "$640"
    get "#{PATH}/guide/check"
    assert_select "#guide_create button.next", 0
  end

  test "starting from last year's copies it, with days named for the new dates" do
    answer_everything
    create
    old = made("Conference 2028")
    start "copy", from: old.id
    assert_equal ["Conference 2029", "", "part"], [answers["name"], answers["starts"], answers["days"][1]["options"][0]["included"]]
    assert(answers["days"].none? { _1["id"] })
    answer "about", name: "Conference 2029", starts: "2029-03-09", ends: "2029-03-10"
    get "#{PATH}/guide/days"
    assert_equal ["Friday 9 March", "Saturday 10 March", "Dinner"], css_select(".days input[type=text]").map { _1["value"] }.compact
    keys = answers["days"].map { _1["key"] }
    answer "days", days: rows({ key: keys[0], name: "Friday 9 March" }, { key: keys[1], name: "Saturday 10 March" }, { key: keys[2], name: "Dinner" })
    answer "choices"
    answer "booking", booking: "both", early_bird: "no", non_members: "no"
    answer "prices"
    answer "registrars", registrars: answers["registrars"]
    answer "form"
    answer "pages", home: "make"
    get "#{PATH}/guide/check"
    assert_select "#guide_replaces", /takes the place of Conference 2028/
    create
    new = made("Conference 2029")
    assert_equal [new.id.to_s, 3], [Radiant::Config["conference.root_group_id"], new.children.count]
    assert_equal ["Friday 9 March", "Saturday 10 March", "Dinner (Conference 2029)"], new.children.map(&:name)
    assert_equal ["Friday 10 March", "Saturday 11 March", "Dinner"], old.reload.children.map(&:name), "last year's is as it was"
  end

  test "if any of it fails, nothing is made" do
    answer_everything
    before = [Group.count, Page.count, Radiant::Config["conference.root_group_id"]]
    Page.create!(title: "In the way", slug: "conference-2028", breadcrumb: "x", parent: @home, status_id: 1)
    create
    assert_redirected_to "#{PATH}/guide/pages"
    RadiantConference::Guide.class_eval { alias_method :kept_store, :store; define_method(:store) { |key, _| ["#{key} is wrong"] } }
    Page.find_by(slug: "conference-2028").destroy
    create
    assert_response :unprocessable_entity
    assert_select "#guide_problems p"
    assert_equal before, [Group.count, Page.count, Radiant::Config["conference.root_group_id"]]
    assert_equal 1, Answers.count
  ensure
    RadiantConference::Guide.class_eval { alias_method :store, :kept_store }
  end

  test "the conference page: opening, closing, and what to look at" do
    get PATH
    assert_response :success
    assert_no_match(/translation missing/i, response.body)
    assert_select "#current_conference h2", "Conference 2027"
    post "#{PATH}/close"
    follow_redirect!
    assert_select "#registration_state", /closed/
    assert_equal false, Radiant::Config["conference.registration_open?"]
    post "#{PATH}/open"
    assert_equal true, Radiant::Config["conference.registration_open?"]
    PageField.delete_all
    @home.update!(status_id: 1)
    get PATH
    assert_select "#conference_suggestions li", 2
    settings("conference.root_group_id" => "")
    get PATH
    assert_select "#current_conference", 0
    assert_select "#copy_from option", "Conference 2027"
  end

  test "answers about a conference that's been replaced are cleared" do
    start "change"
    settings("conference.root_group_id" => @other.id.to_s)
    get "#{PATH}/guide/about"
    assert_redirected_to PATH
    assert_equal 0, Answers.count
  end

  test "readers are found by any part of their name or email" do
    get "#{PATH}/guide/find-readers", params: { q: "ra jon" }
    assert_select "option[value='Rae Jones (#{@rae.id})']", 1
    get "#{PATH}/guide/find-readers", params: { q: "a" }
    assert_equal "", response.body
  end

  test "every question's page" do
    start "change"
    RadiantConference::Guide::QUESTIONS.each do |question|
      get "#{PATH}/guide/#{question}"
      assert_response :success, question
      assert_no_match(/translation missing/i, response.body, question)
    end
  end
end
