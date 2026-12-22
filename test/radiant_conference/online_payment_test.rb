require "test_helper"
require "json"
require "open3"
require "rbconfig"

class OnlinePaymentTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  P = RadiantConference::OnlinePayment

  Group = Struct.new(:id, :ancestry)
  Result = Data.define(:reference, :paid, :amount, :message)

  # The conference (1), its days (2, 3), a day's options (31, 32) and an
  # ordinary group (99).
  GROUPS = [[1, nil], [2, "1"], [3, "1"], [31, "1/3"], [32, "1/3"], [99, nil]].to_h { |id, a| [id, Group.new(id, a)] }.freeze

  # Runs the old pay_online and payment_finished
  # (app/controllers/conference_subscriptions_controller.rb) in a separate
  # Ruby, with PxPay and the records stubbed, and prints what they did.
  def old(cases)
    script = <<~'RUBY'
      require "json"
      require "bigdecimal"
      class ReaderActionController
        def self.method_missing(*) = nil
        def self.respond_to_missing?(*) = true
      end
      GroupRec = Struct.new(:id, :ancestry) do
        def is_conference_group? = ancestry.to_s.split("/").map(&:to_i).push(id).include?(1)
      end
      class Group
        def self.find(id) = $groups.fetch(id.to_i)
      end
      Sub = Struct.new(:id, :levy, :group_ids, :partner_group_ids, :paid_amount, :paid_at, :saved, :reader) do
        def save = self.saved = true
      end
      class ConferenceSubscription; def self.find(id) = ($looked_up = id.to_i; $sub); end
      class PxPayParty
        def self.payment_url_for(args) = ($started = args; "https://pxpay/1")
        def self.payment_response(_) = $answer
      end
      load File.join(ARGV[0], "legacy/app/controllers/conference_subscriptions_controller.rb")
      class ConferenceSubscriptionsController
        attr_accessor :params, :out
        def redirect_to(url) = @out = { "redirect" => url }
        def render(view) = @out = { "render" => view.to_s }
        def flash = {}
        def payment_finished_conference_subscription_url = "https://site/conference_subscriptions/#{params[:id]}/payment_finished"
        def subscription = nil
      end
      data = JSON.parse(ARGV[1])
      $groups = data["groups"].to_h { |id, a| [id, GroupRec.new(id, a)] }
      out = data["cases"].map do |c|
        joined = []
        reader = Struct.new(:groups).new(joined)
        $sub = Sub.new(7, BigDecimal(c["levy"]), c["group_ids"], c["partner_group_ids"], nil, nil, false, reader)
        ctl = ConferenceSubscriptionsController.new
        ctl.define_singleton_method(:reader) { reader }
        if c["step"] == "start"
          ctl.params = { id: "7" }
          ctl.pay_online
          { "started" => $started.transform_keys(&:to_s).transform_values(&:to_s), "out" => ctl.out }
        else
          $answer = { "MerchantReference" => "ConferenceSubscription:7", "Success" => c["success"], "AmountSettlement" => c["amount"] }
          ctl.params = { id: "7", result: "x" }
          ctl.payment_finished
          { "out" => ctl.out, "paid_amount" => $sub.paid_amount.to_s, "paid" => !$sub.paid_at.nil?, "saved" => $sub.saved,
            "joined" => joined.map(&:id) }
        end
      end
      puts JSON.generate(out)
    RUBY
    data = { groups: GROUPS.values.map(&:to_a), cases: }
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", script, ROOT, JSON.generate(data))
    assert status.success?, err
    JSON.parse(out)
  end

  class Gateway
    attr_reader :started
    def start(**args) = (@started = args; Struct.new(:url, :id).new("https://pay/1", "1"))
  end

  def test_starting_matches_the_old_controller
    old_start = old([{ "step" => "start", "levy" => "450", "group_ids" => [1], "partner_group_ids" => [] }]).first
    gateway = Gateway.new
    url = "https://site/conference_subscriptions/7/payment_finished"
    P.start(gateway, subscription_id: 7, levy: BigDecimal("450"), return_url: url)
    assert_equal BigDecimal(450), BigDecimal(old_start["started"].delete("amount"))
    assert_equal({ "merchant_reference" => "ConferenceSubscription:7", "return_url" => url }, old_start["started"])
    assert_equal({ amount: BigDecimal("450"), reference: "ConferenceSubscription:7", return_url: url, notification_url: nil }, gateway.started)
  end

  def test_paying_matches_the_old_controller
    cases = [
      { "success" => "1", "amount" => "450.00", "group_ids" => [1, 2, 3, 31, 99], "partner_group_ids" => [32] },
      { "success" => "1", "amount" => "120.00", "group_ids" => ["2"], "partner_group_ids" => [] },
      { "success" => "0", "amount" => "0.00", "group_ids" => [2], "partner_group_ids" => [] }
    ].map { |c| c.merge("step" => "finish", "levy" => "450") }
    old(cases).zip(cases).each do |o, c|
      result = Result.new(reference: "ConferenceSubscription:7", paid: c["success"] == "1", amount: BigDecimal(c["amount"]),
                          message: "")
      assert_equal 7, P.subscription_id(result.reference)
      if P.outcome(result, levy: result.amount, already_paid: false) == :pay
        paid = P.paid(result, now: Time.at(0))
        assert_equal [BigDecimal(o["paid_amount"]), true, true, { "render" => "paid" }],
                     [paid.paid_amount, o["paid"], o["saved"], o["out"]], c.inspect
        assert_equal o["joined"], P.groups_to_join(c["group_ids"], groups: GROUPS, holder: GROUPS[1]), c.inspect
        partner = c["partner_group_ids"] - o["joined"]
        assert_equal o["joined"] + partner, P.groups_to_join(c["group_ids"], c["partner_group_ids"], groups: GROUPS, holder: GROUPS[1])
      else
        assert_equal [false, false, { "render" => "new" }], [o["paid"], o["saved"], o["out"]], c.inspect
      end
    end
  end

  # As Dean decided: the old online payment left out the partner's day
  # options, so an option only the partner chose was missing from the
  # registrar's list. The registrar's own payment path joined them.
  def test_the_partner_s_options_are_joined_too
    o = old([{ "step" => "finish", "levy" => "450", "success" => "1", "amount" => "450", "group_ids" => [3, 31],
               "partner_group_ids" => [32] }]).first
    assert_equal [3, 31], o["joined"], "the old online payment"
    assert_equal [3, 31, 32], P.groups_to_join([3, 31], [32], groups: GROUPS, holder: GROUPS[1])
    assert_equal [3, 31], P.groups_to_join([3, 31], [31], groups: GROUPS, holder: GROUPS[1]), "the same option once"
    assert_equal [3, 31], P.groups_to_join([3, 31], nil, groups: GROUPS, holder: GROUPS[1]), "a single registration"
    controller = File.read(File.join(ROOT, "legacy/app/controllers/conference_subscriptions_controller.rb"))
    assert_includes controller, "      @subscription.partner_group_ids.map{ |gid|
        reader.groups << Group.find(gid)", "the registrar's path"
  end

  def test_a_payment_is_recorded_once
    paid = Result.new(reference: "ConferenceSubscription:7", paid: true, amount: BigDecimal(450), message: "APPROVED")
    assert_equal :pay, P.outcome(paid, levy: "450.00", already_paid: false)
    assert_equal :already_paid, P.outcome(paid, levy: 450, already_paid: true)
    assert_equal :not_paid, P.outcome(paid.with(paid: false), levy: 450, already_paid: false)
    assert_equal :not_paid, P.outcome(paid.with(paid: false), levy: 450, already_paid: true)
  end

  def test_the_amount_paid_must_match_the_levy
    paid = Result.new(reference: "ConferenceSubscription:7", paid: true, amount: BigDecimal("450"), message: "APPROVED")
    assert_equal :wrong_amount, P.outcome(paid, levy: "450.01", already_paid: false)
    assert_equal :wrong_amount, P.outcome(paid.with(amount: BigDecimal(45)), levy: 450, already_paid: false)
    assert_equal :already_paid, P.outcome(paid, levy: 999, already_paid: true), "nothing more to do once paid"
    old = File.read(File.join(ROOT, "legacy/app/controllers/conference_subscriptions_controller.rb"))
    assert_includes old, "conference_subscription.paid_amount = result['AmountSettlement']", "the old code stored whatever was paid"
  end

  def test_references
    assert_equal "ConferenceSubscription:7", P.reference(7)
    assert_equal 7, P.subscription_id("ConferenceSubscription:7")
    [nil, "Order:7", "ConferenceSubscription:", "ConferenceSubscription:7x"].each { assert_nil P.subscription_id(_1) }
    old = File.read(File.join(ROOT, "legacy/app/controllers/conference_subscriptions_controller.rb"))
    assert_includes old, "id = result['MerchantReference'].split(':')[1]\n    conference_subscription = ConferenceSubscription.find(params[:id])"
  end
end
