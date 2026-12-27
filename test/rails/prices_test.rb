require "rails/test_helper"

# Early-bird and non-member prices, booking the full conference only,
# opening and closing, and ticks below an option.
class PricesTest < ActionDispatch::IntegrationTest
  include ConferenceSite

  setup do
    @members = group("Members")
    settings("membership.members_group_id" => @members.id.to_s)
    @conference.update!(early_bird_price: 250, non_member_price: 400, non_member_early_bird_price: 350)
    @saturday.update!(early_bird_price: 70)
  end

  def register(groups, options = {}, **fields)
    post "/conference_subscriptions", params: form(groups, options, **fields)
    mine&.levy
  end

  test "early-bird prices go by the day they registered" do
    settings("conference.early_bird_until" => Date.current.iso8601)
    sign_in @ann
    get "/conference_subscriptions/new"
    assert_select ".rate_note", /early-bird prices/
    assert_select "li[data-level='0'][data-price='250'] > .levy", "$250"
    assert_equal 110, register([@saturday])
    travel 3.days do
      sign_in @ann
      assert_equal 265, register([@conference], { [@friday, :own] => @trip }), "changed later, the price stays"
      mine.destroy!
      assert_equal 315, register([@conference], { [@friday, :own] => @trip })
    end
  end

  test "non-members' prices, where the settings have them" do
    sign_in @ann
    choices = [[@conference], { [@friday, :own] => @talks }]
    assert_equal 300, register(*choices)
    settings("conference.non_member_prices?" => "true")
    get at(mine, "edit")
    assert_select ".rate_note", /non-members/
    assert_equal 400, register(*choices)
    assert_equal 120, register([@saturday]), "blank is the same as usual"
    settings("conference.early_bird_until" => Date.current.iso8601)
    assert_equal 350, register(*choices)
    @ann.groups << group("North", @members)
    assert_equal 250, register(*choices)
    settings("membership.members_group_id" => "", "conference.early_bird_until" => "")
    @ann.reload.groups.clear
    assert_equal 300, register(*choices), "nobody's a member without a members group"
  end

  test "a registrar's form has the prices of the person they register" do
    settings("conference.non_member_prices?" => "true")
    @rae.groups << @members
    sign_in @rae
    get "/group_admin/#{@conference.id}/edit/#{@ann.id}"
    assert_select "li[data-level='0'][data-price='400']"
    assert_equal 400, register([@conference], { [@friday, :own] => @talks }, reader_id: @ann.id)
  end

  test "the full conference only" do
    settings("conference.book_by_day?" => "false")
    sign_in @ann
    get "/conference_subscriptions/new"
    assert_select "li[data-level='1'] > input[type=checkbox][hidden][checked]", 2
    assert_select "li[data-level='1'] > .levy", ""
    assert_equal 315, register([@saturday], { [@friday, :own] => @trip })
    assert_equal [@conference, @friday, @saturday, @trip].map(&:id).sort, mine.group_ids.sort
    register([])
    assert_response :unprocessable_entity
    assert_select "#errorExplanation li", /option for Friday/
  end

  test "closed: only registrars register, and what's booked can be paid" do
    booked = registered(@ann, paid: false, method: "online")
    settings("conference.registration_open?" => "false")
    sign_in @ann
    get "/account"
    assert_select ".conference a[href='#{at(booked, "pay_online")}']"
    get at(booked, "pay_online")
    assert_redirected_to "https://pay.example/session"
    get at(booked, "edit")
    assert_redirected_to "/account"
    assert_match(/isn't open/, flash[:error])
    patch at(booked), params: form([@saturday])
    assert_equal 160, booked.reload.levy
    sign_in person("Bob", "Lee")
    get "/account"
    assert_select ".conference", 0
    get "/conference_subscriptions/new"
    assert_redirected_to "/account"
    sign_in @rae
    assert_select ".conference", 0
    get "/group_admin/#{@conference.id}/edit/#{@ann.id}"
    assert_response :success
    patch at(booked), params: form([@saturday], reader_id: @ann.id, payment_method: "online")
    assert_equal 120, booked.reload.levy
  end

  test "ticks below an option count for whoever chose it" do
    soils = group("Soils", @talks, conference_price: 10, extra_levy: 5)
    pests = group("Pests", @talks, conference_price: 7)
    sign_in @ann
    couple = { single_or_couple: "couple", partner_name: "Pat", member_name: "Ann" }
    ticks = { conference_partner_extras: [soils.id, pests.id] }
    params = form([@friday, soils], { [@friday, :own] => @talks, [@friday, :partner] => @talks }, **couple).merge(ticks)
    post "/conference_subscriptions", params: params
    assert_equal [2 * 40 + 2 * 100 + 10 + 17, [@friday, @talks, soils].map(&:id), [@talks, soils, pests].map(&:id)], [mine.levy, mine.group_ids, mine.partner_group_ids]
    get at(mine, "edit")
    assert_select "input.partner[checked][value='#{pests.id}']"
    assert_select "input.member[checked][value='#{pests.id}']", 0

    post "/conference_subscriptions", params: form([@conference, soils], { [@friday, :own] => @talks, [@friday, :partner] => @trip }, **couple).merge(ticks)
    assert_equal [600 + 15 + 5, [@trip.id]], [mine.levy, mine.partner_group_ids], "the partner didn't choose the talks"

    mine.update!(paid_at: Time.current, paid_amount: 620)
    get at(mine, "receipt")
    assert_match(/Soils/, response.body)
    assert_no_match(/Pests/, response.body)
    sign_in @rae
    get "/group_admin/#{soils.id}"
    assert_select "h2", /\(1\)/
    get "/conference_subscriptions"
    assert_match(/Soils/, response.body)
  end

  test "the settings page refuses a date that isn't one" do
    user("admin", admin: true)
    reset!
    post "/admin/login", params: { username_or_email: "admin", password: "password" }
    put "/admin/reader_settings", params: { config: { "conference.early_bird_until" => "soon" } }
    assert_select "#conference_settings .error", /isn't a date/
    assert_nil Radiant::Config["conference.early_bird_until"].presence
    get "/admin/readers/groups/#{@conference.id}/edit"
    assert_select "input[name='group[non_member_early_bird_price]'][value='350']"
    get "/admin/readers/groups/#{@trip.id}/edit"
    assert_select "input[name='group[early_bird_price]']", 0
  end
end
