require "rails/test_helper"

# A member registering, changing their registration and paying online.
class RegisteringTest < ActionDispatch::IntegrationTest
  include ConferenceSite

  def answer(registration, paid: true, amount: registration.levy, reference: "ConferenceSubscription:#{registration.id}")
    @provider.answer = ConferenceSite::Payments::Result.new(reference:, paid:, amount: BigDecimal(amount.to_s), message: "")
  end

  test "every page needs a signed-in reader" do
    registration = registered(@ann)
    ["/conference_subscriptions", "/conference_subscriptions/new", "/conference_subscriptions/invite", "/conference_subscriptions/email",
     at(registration, "edit"), at(registration, "receipt"), at(registration, "pay_online"), "/branch_admin/#{@friday.id}"].each do |path|
      get path
      assert_redirected_to "/account/login", path
    end
    post "/conference_subscriptions", params: form([@friday])
    assert_redirected_to "/account/login"
  end

  test "the form shows the conference, its days and options, and prices" do
    sign_in @ann
    get "/conference_subscriptions/new"
    assert_response :success
    assert_select "li[data-level='0'] > .levy", "$300"
    assert_select "li[data-level='1'] > label", 2
    assert_select "input[type=radio][name='conference_day_#{@friday.id}_option']", 2
    assert_select "input[type=radio][name='conference_day_#{@friday.id}_partner_option']", 2
    assert_select ".details", /Smith.*1 Tree Road|1 Tree Road/m
    assert_equal 0, Registration.count, "nothing is saved until they register"
  end

  test "registering for a day goes on to pay for it" do
    sign_in @ann
    post "/conference_subscriptions", params: form([@friday], { [@friday, :own] => @trip }, notes: "No nuts", first_conference: "1")
    assert_redirected_to at(mine, "pay_online")
    assert_equal [160, "online", nil, [@friday.id, @trip.id], "No nuts", true],
                 [mine.levy, mine.payment_method, mine.paid_at, mine.group_ids, mine.notes, mine.first_conference]
    assert_empty groups_of(@ann)
    follow_redirect!
    assert_redirected_to "https://pay.example/session"
    assert_equal [{ amount: BigDecimal(160), reference: "ConferenceSubscription:#{mine.id}",
                    return_url: "http://www.example.com#{at(mine, "payment_finished")}",
                    notification_url: "http://www.example.com/conference_subscriptions/payment_notification" }], @provider.started
  end

  test "a couple, by the day" do
    sign_in @ann
    post "/conference_subscriptions", params: form([@friday], { [@friday, :own] => @trip, [@friday, :partner] => @talks },
                                                   single_or_couple: "couple", member_name: "Ann S", partner_name: "Pat")
    assert_equal [2 * 40 + 2 * 100 + 20, [@talks.id]], [mine.levy, mine.partner_group_ids]
  end

  test "the full conference takes in every day, and every day is the full conference" do
    sign_in @ann
    [[@conference], [@friday, @saturday]].each do |ticked|
      post "/conference_subscriptions", params: form(ticked, { [@friday, :own] => @trip })
      assert_equal [315, [@conference, @friday, @saturday, @trip].map(&:id).sort], [mine.levy, mine.group_ids.sort]
    end
    assert_equal 1, Registration.count
  end

  test "something must be chosen, with an option for a day that has them" do
    sign_in @ann
    post "/conference_subscriptions", params: form([])
    assert_response :unprocessable_entity
    assert_select "#errorExplanation li", "Choose the full conference or at least one day."
    post "/conference_subscriptions", params: form([@friday], single_or_couple: "couple", notes: "No nuts")
    assert_select "#errorExplanation li", 2
    assert_select "textarea", "No nuts"
    assert_select "input[type=checkbox][checked][value='#{@friday.id}']"
    assert_equal 0, Registration.count
  end

  test "groups outside the conference, and another day's option, don't count" do
    sign_in @ann
    post "/conference_subscriptions", params: form([@saturday, @other, @trip], { [@saturday, :own] => @other, [@friday, :own] => @trip })
    assert_equal [120, [@saturday.id]], [mine.levy, mine.group_ids]
  end

  test "odd posts are refused or ignored, not errors" do
    sign_in @ann
    post "/conference_subscriptions", params: { conference_subscription: "x", "conference_day_#{@friday.id}_option": ["1"] }
    assert_response :unprocessable_entity
    post "/conference_subscriptions", params: form([@saturday], single_or_couple: "crowd")
    assert_response :unprocessable_entity
  end

  test "a member sets only their form's fields, on their own registration" do
    bob = registered(person("Bob", "Lee"), paid: false)
    sign_in @ann
    post "/conference_subscriptions", params: form([@saturday], paid_amount: 120, paid_at: "2026-12-01", payment_method: "no-charge")
    assert_equal [nil, 0, "online"], [mine.paid_at, mine.paid_amount, mine.payment_method]
    post "/conference_subscriptions", params: form([@saturday], reader_id: bob.reader_id)
    assert_redirected_to "/membership/details"
    assert_equal "You do not have registrar access", flash[:error]
    patch at(bob), params: form([@saturday])
    get at(bob, "edit")
    assert_redirected_to "/membership/details"
    get at(bob, "pay_online")
    get at(bob, "receipt")
    delete at(bob)
    assert_equal "You do not have registrar access", flash[:error]
    assert_equal [@friday.id, @trip.id], bob.reload.group_ids
    assert_nil @provider.started
  end

  test "new goes to the registration they have, to change it" do
    registration = registered(@ann, paid: false, method: "online")
    sign_in @ann
    get "/conference_subscriptions/new"
    assert_redirected_to at(registration, "edit")
    follow_redirect!
    assert_select "input[type=radio][checked][value='#{@trip.id}']", 1
    patch at(registration), params: form([@saturday])
    assert_redirected_to at(registration, "pay_online")
    assert_equal "Your conference registration has been updated", flash[:notice]
    assert_equal 120, registration.reload.levy
  end

  test "once it's paid, by any method, only a registrar can change it" do
    registration = registered(@ann)
    sign_in @ann
    %w[online cheque no-charge].each do |method|
      registration.update!(payment_method: method)
      get at(registration, "edit")
      assert_redirected_to "/membership/details"
      assert_equal "Your registration has been paid. To change it, please contact the registrar.", flash[:error], method
      patch at(registration), params: form([@saturday])
      assert_match(/has been paid/, flash[:error], method)
      post "/conference_subscriptions", params: form([@saturday])
      assert_match(/has been paid/, flash[:error], method)
      assert_equal [@friday.id, @trip.id], registration.reload.group_ids, method
    end
    get at(registration, "pay_online")
    assert_redirected_to at(registration, "receipt")
    sign_in @rae
    get at(registration, "edit")
    assert_response :success
  end

  test "the receipt's tax number: the conference's, or the organisation's, or none" do
    registration = registered(@ann)
    sign_in @ann
    receipt = -> { get at(registration, "receipt"); css_select("body").text }
    assert_no_match(/GST|tax/i, receipt.())
    assert_match(/Invoice C\d{4}-#{@ann.reload.membership_id}/, receipt.())
    settings("membership.tax_label" => "GST#", "membership.tax_number" => "11-111-111")
    assert_equal 2, receipt.().scan("GST# 11-111-111").size, "at the top and under the total"
    assert_match(/Tax invoice C\d{4}-/, receipt.())
    settings("conference.receipt_tax_number" => "22-222-222")
    assert_equal 2, receipt.().scan("GST# 22-222-222").size
    assert_no_match(/11-111-111/, receipt.())
    settings("conference.receipt_tax_number" => " ", "membership.tax_number" => "")
    assert_no_match(/GST/, receipt.())
  end

  test "coming back from paying records it and joins the groups, once" do
    registration = registered(@ann, partner: @talks, paid: false, method: "online")
    @ann.groups << @other
    answer(registration)
    2.times do
      get at(registration, "payment_finished"), params: { sessionId: "s1" }
      assert_select "h2", "Online payment succeeded"
    end
    assert_equal [160, "online", true], [registration.reload.paid_amount, registration.payment_method, registration.paid?]
    assert_equal [@friday, @trip, @talks, @other].map(&:id).sort, groups_of(@ann)
  end

  test "the provider's notice records it too, without signing in or a form token" do
    ActionController::Base.allow_forgery_protection = true
    registration = registered(@ann, paid: false)
    answer(registration)
    post "/conference_subscriptions/payment_notification", params: { sessionId: "s1" }
    assert_response :ok
    assert registration.reload.paid?
    answer(registration, reference: "Order:#{registration.id}")
    get "/conference_subscriptions/payment_notification"
    assert_response :not_found
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "a payment declined, or for the wrong amount, doesn't mark it paid" do
    registration = registered(@ann, paid: false)
    answer(registration, paid: false)
    get at(registration, "payment_finished")
    assert_select "a[href='#{at(registration, "edit")}']"
    answer(registration, amount: 1)
    get at(registration, "payment_finished")
    assert_select "h2", "Your payment needs checking"
    assert_not registration.reload.paid?
    assert_empty groups_of(@ann)
  end

  test "nothing to pay, and no online payments, say so" do
    registration = registered(@ann, paid: false).tap { _1.update!(levy: 0) }
    sign_in @ann
    get at(registration, "pay_online")
    assert_redirected_to "/membership/details"
    assert_match(/nothing to pay/, flash[:error])
    registration.update!(levy: 10)
    ConferenceSite::Payments.gateway = ConferenceSite::Payments::None.new
    get at(registration, "pay_online")
    assert_match(/isn't taking online payments/, flash[:error])
    get at(registration, "payment_finished")
    assert_response :not_found
  end

  test "the receipt, with each person's choices, once it's paid" do
    registration = registered(@ann, partner: @talks, paid: false, pickups_from_to_conference: "Tree Hotel")
    sign_in @ann
    get at(registration, "receipt")
    assert_redirected_to "/membership/details"
    registration.update!(paid_at: Time.current, paid_amount: 160)
    @trip.update!(name: "Field trip<r:hide> (max 40)</r:hide>")
    get at(registration, "receipt")
    assert_response :success
    text = css_select("body").text.squish
    assert_match(/Friday Your choice: Field trip Your partner's choice: Talks/, text)
    assert_match(/Total: \$160.00/, text)
    assert_match(/You will be staying at: Tree Hotel/, text)
    assert_no_match(/max 40|r:hide/, text)
  end

  test "with no conference, the pages say so" do
    settings("conference.root_group_id" => "")
    sign_in @ann
    %w[/conference_subscriptions/new /conference_subscriptions /conference_subscriptions/invite].each do |path|
      get path
      assert_redirected_to "/membership/details"
      assert_match(/no conference/, flash[:error])
    end
    get "/membership/details"
    get "/membership/details"
    assert_select "td h2", { text: "Conference", count: 0 }
  end

  test "the member's details page says whether they're registered" do
    sign_in @ann
    get "/membership/details"
    assert_select "td h2", "Conference"
    assert_select "a[href='/conference_subscriptions/new']", "Register online"
    registration = registered(@ann)
    get "/membership/details"
    assert_select "a[href='#{at(registration, "receipt")}']"
  end

  test "the flight is asked for only when the setting says so" do
    sign_in @ann
    get "/conference_subscriptions/new"
    assert_select "input[name*=pickup_from_incoming_flight]", 0
    settings("conference.ask_flight_info_for_pickup" => "true")
    get "/conference_subscriptions/new"
    assert_select "input[name*=pickup_from_incoming_flight]", 1
  end

  test "a group's description can't carry a script" do
    @friday.update!(description: "<em>Forest</em><script>alert(1)</script>")
    sign_in @ann
    get "/conference_subscriptions/new"
    assert_select ".description em", "Forest"
    assert_select ".description script", 0
  end
end
