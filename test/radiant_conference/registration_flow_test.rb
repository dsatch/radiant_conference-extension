require "test_helper"
require "json"
require "open3"
require "rbconfig"

class RegistrationFlowTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  F = RadiantConference::RegistrationFlow
  NOW = Time.utc(2027, 3, 1, 9)

  # id, ancestry, conference_price, extra_levy, day_registration_fee: the
  # conference (1), two days (2, 3), their options, and an ordinary group.
  GROUP_ROWS = [[1, nil, 0, nil, nil], [2, "1", 120, nil, 10], [3, "1", 100, nil, 10],
                [21, "1/2", 40, 5, nil], [22, "1/2", 25, nil, nil], [31, "1/3", 30, nil, nil], [99, nil, 0, nil, nil]].freeze

  GroupRec = Struct.new(:id, :ancestry, :conference_price, :extra_levy, :day_registration_fee) do
    def is_conference_group? = ancestry.to_s.split("/").map(&:to_i).push(id).include?(1)
  end

  # The group finder the levy rules take.
  class Groups
    def initialize(rows, holder_price) = (@all = rows.to_h { |r| [r[0], GroupRec.new(*r)] }) && (@all[1].conference_price = holder_price)
    def find(ids) = ids.is_a?(Array) ? ids.map { find(_1) } : @all.fetch(ids.to_i)
    def conference_groups_holder = @all[1]
  end

  Sub = Struct.new(:id, :reader_id, :single_or_couple, :payment_method, :paid_amount, :paid_at, :levy,
                   :group_ids, :partner_group_ids, keyword_init: true) do
    def couple? = single_or_couple == 'couple'
    def save = true
  end

  # Each case: who is saving (member 5 or registrar 8), which action, the
  # registration before, the fields posted and the day options chosen.
  CASES = [
    { "action" => "create", "current" => 5, "holder_price" => 0, "before" => {},
      "fields" => { "reader_id" => 5, "single_or_couple" => "couple", "payment_method" => "online", "group_ids" => ["2", "3"] },
      "params" => { "conference_day_2_option" => "21", "conference_day_2_partner_option" => "21", "conference_day_3_partner_option" => "31" } },
    { "action" => "create", "current" => 8, "holder_price" => 0, "before" => {},
      "fields" => { "reader_id" => 5, "single_or_couple" => "single", "payment_method" => "cheque", "paid_amount" => "130", "group_ids" => ["2"] },
      "params" => { "conference_day_2_option" => "22" } },
    { "action" => "create", "current" => 8, "holder_price" => 300, "before" => {},
      "fields" => { "reader_id" => 5, "single_or_couple" => "couple", "payment_method" => "no-charge", "group_ids" => ["1", "2", "3"] },
      "params" => { "conference_day_2_option" => "21", "conference_day_2_partner_option" => "22" } },
    { "action" => "create", "current" => 8, "holder_price" => 0, "before" => {},
      "fields" => { "reader_id" => 8, "single_or_couple" => "single", "payment_method" => "online", "group_ids" => ["3"] }, "params" => {} },
    { "action" => "create", "current" => 5, "holder_price" => 0, "before" => {},
      "fields" => { "reader_id" => 5, "single_or_couple" => "single", "payment_method" => "no-charge", "group_ids" => ["3"] }, "params" => {} },
    { "action" => "create", "current" => 8, "holder_price" => 0, "before" => {},
      "fields" => { "reader_id" => 8, "single_or_couple" => "single", "payment_method" => "cheque", "paid_amount" => "110", "group_ids" => ["3"] }, "params" => {} },
    { "action" => "update", "current" => 5, "holder_price" => 0, "before" => { "payment_method" => "online", "group_ids" => [2] },
      "fields" => { "single_or_couple" => "single", "group_ids" => ["2", "3"] }, "params" => { "conference_day_3_option" => "31" } },
    { "action" => "update", "current" => 8, "holder_price" => 0, "before" => { "payment_method" => "cheque", "group_ids" => [2] },
      "fields" => { "single_or_couple" => "single", "payment_method" => "cheque", "group_ids" => ["2"] }, "params" => {} },
    { "action" => "update", "current" => 8, "holder_price" => 0,
      "before" => { "payment_method" => "cheque", "paid_amount" => 120, "paid_at" => "2027-02-01", "group_ids" => [2] },
      "fields" => { "single_or_couple" => "couple", "group_ids" => ["2", "3"] },
      "params" => { "conference_day_3_option" => "31", "conference_day_3_partner_option" => "31" } },
    { "action" => "update", "current" => 8, "holder_price" => 0,
      "before" => { "payment_method" => "credit-card", "paid_amount" => 0, "paid_at" => "2027-02-01", "group_ids" => [3] },
      "fields" => { "single_or_couple" => "single", "group_ids" => ["3"] }, "params" => {} }
  ].then { |cases| JSON.parse(JSON.generate(cases), freeze: true) }

  # Runs the old create and update (app/controllers/conference_subscriptions_controller.rb)
  # in a separate Ruby, with the records stubbed, and prints what they did.
  def old
    script = <<~'RUBY'
      require "json"
      class ReaderActionController
        def self.method_missing(*) = nil
        def self.respond_to_missing?(*) = true
      end
      GroupRec = Struct.new(:id, :ancestry, :conference_price, :extra_levy, :day_registration_fee) do
        def is_conference_group? = ancestry.to_s.split("/").map(&:to_i).push(id).include?(1)
      end
      class Group
        def self.find(ids) = ids.is_a?(Array) ? ids.map { find(_1) } : $groups.fetch(ids.to_i)
        def self.conference_groups_holder = $groups[1]
      end
      Membership = Struct.new(:group, :reader) do
        def destroy = (reader.left << group.id; reader.memberships.delete(self))
      end
      ReaderRec = Struct.new(:id, :groups, :memberships, :left, :registrar) do
        def is_conference_registrar? = registrar
      end
      Sub = Struct.new(:id, :reader_id, :single_or_couple, :payment_method, :paid_amount, :paid_at, :levy,
                       :group_ids, :partner_group_ids, :reader) do
        def update_attributes(h) = h.each { |k, v| self[k] = (k == "paid_amount" ? Integer(v) : v) }
        def update_attribute(k, v) = self[k] = v
        def valid? = true
        def save = true
        def couple? = single_or_couple == 'couple'
        def paid? = !paid_at.nil?
      end
      load File.join(ARGV[0], "legacy/app/controllers/conference_subscriptions_controller.rb")
      class ConferenceSubscriptionsController
        attr_accessor :params, :out, :current_reader, :flash
        def redirect_to(url) = @out = url.to_s
        def pay_online_conference_subscription_path(_) = "pay_online"
        def conference_subscriptions_path = "index"
        def branch_admin_path(_) = "conference_group"
        def edit_conference_subscription_path(_) = "edit"
      end
      data = JSON.parse(ARGV[1])
      out = data["cases"].map do |c|
        $groups = data["groups"].to_h { |r| [r[0], GroupRec.new(*r)] }
        $groups[1].conference_price = c["holder_price"]
        member = ReaderRec.new(5, [], [], [], false)
        registrar = ReaderRec.new(8, [], [], [], true)
        readers = { 5 => member, 8 => registrar }
        b = c["before"]
        owner = readers.fetch(c["fields"]["reader_id"] || 5)
        sub = Sub.new(7, owner.id, "single", b["payment_method"], b["paid_amount"] || 0, b["paid_at"], nil, b["group_ids"], [], owner)
        owner.memberships.concat(b["group_ids"].to_a.map { Membership.new($groups[_1], owner) })
        ctl = ConferenceSubscriptionsController.new
        ctl.current_reader = readers.fetch(c["current"])
        ctl.flash = {}
        ctl.params = { conference_subscription: c["fields"] }.merge(c["params"].transform_keys(&:to_s))
        ctl.params[:id] = "7" if c["action"] == "update"
        ctl.instance_variable_set(:@subscription, sub)
        ctl.define_singleton_method(:subscription) { @subscription }
        ctl.define_singleton_method(:reader) { owner }
        ctl.send(c["action"])
        def gm(g) = g.respond_to?(:id) ? g.id : g
        { "redirect" => ctl.out, "notice" => ctl.flash[:notice], "levy" => sub.levy, "group_ids" => sub.group_ids.map(&:to_i),
          "partner_group_ids" => sub.partner_group_ids.map(&:to_i), "paid" => !sub.paid_at.nil?, "paid_now" => sub.paid_at.is_a?(Time),
          "left" => owner.left, "joined" => owner.groups.map { gm(_1) } }
      end
      puts JSON.generate(out)
    RUBY
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", script, ROOT, JSON.generate(groups: GROUP_ROWS, cases: CASES))
    assert status.success?, err
    JSON.parse(out)
  end

  def new_results
    CASES.map do |c|
      groups = Groups.new(GROUP_ROWS, c["holder_price"])
      b = c["before"]
      sub = Sub.new(id: 7, reader_id: 5, single_or_couple: "single", payment_method: b["payment_method"], paid_amount: b["paid_amount"] || 0,
                    paid_at: b["paid_at"], group_ids: b["group_ids"].dup, partner_group_ids: [])
      fields = F.permitted(c["fields"], subscription: sub, current_reader_id: c["current"], registrar: c["current"] == 8)
      fields.each { |k, v| sub[k] = (k == "paid_amount" ? Integer(v) : v.dup) }
      saved = F.save(sub, c["params"], groups:, creating: c["action"] == "create", current_reader_id: c["current"],
                     registrar: c["current"] == 8, now: NOW)
      left = saved.leave_conference_groups ? b["group_ids"].to_a : []
      { "redirect" => saved.redirect.to_s, "notice" => saved.notice && "Your conference subscription has been updated",
        "levy" => sub.levy, "group_ids" => sub.group_ids.map(&:to_i), "partner_group_ids" => sub.partner_group_ids.map(&:to_i),
        "paid" => !sub.paid_at.nil?, "paid_now" => sub.paid_at == NOW, "left" => left, "joined" => saved.join }
    end
  end

  # Apart from joining each group once: the old code joined a group the
  # member and the partner both chose twice.
  def test_saving_matches_the_old_controller
    twice = 0
    old.zip(new_results, CASES).each_with_index do |(o, n, c), i|
      twice += 1 if o["joined"].uniq != o["joined"]
      assert_equal o.merge("joined" => o["joined"].uniq), n, "case #{i}: #{c["action"]} by #{c["current"]}"
    end
    assert_equal 1, twice, "one case joins a group twice in the old code"
  end

  # The cases cover each way out.
  def test_the_cases_cover_each_outcome
    results = new_results
    assert_equal %w[edit index pay_online conference_group].sort, results.map { _1["redirect"] }.uniq.sort
    assert results.any? { _1["paid_now"] } && results.any? { !_1["paid"] }
    assert results.any? { _1["left"].any? }
    assert results.any? { |r| r["partner_group_ids"].intersect?(r["group_ids"]) && r["joined"].any? }, "an option chosen by both"
    assert results.all? { |r| r["joined"] == r["joined"].uniq }, "each group joined once"
  end

  def test_registrars
    assert F.registrar?(8, "3, 8,12")
    refute F.registrar?(5, "3, 8,12")
    refute F.registrar?(nil, "")
    refute F.registrar?(0, nil)
    assert_equal [3, 8, 12], F.registrar_ids(" 3, 8,12")
  end

  def test_who_may_open_a_registration
    sub = Sub.new(reader_id: 5)
    assert F.may_open?(sub, current_reader_id: 5, registrar: false)
    refute F.may_open?(sub, current_reader_id: 6, registrar: false)
    assert F.may_open?(sub, current_reader_id: 8, registrar: true)
  end

  # The person editing must be a registrar to change a paid registration.
  def test_a_paid_registration_can_be_changed_only_by_a_registrar
    assert F.editable?(Sub.new(paid_at: nil, payment_method: "online"), registrar: false)
    assert F.editable?(Sub.new(paid_at: nil, payment_method: "cheque"), registrar: false)
    %w[cheque direct-credit credit-card online no-charge].each do |method|
      refute F.editable?(Sub.new(paid_at: NOW, payment_method: method), registrar: false), method
      assert F.editable?(Sub.new(paid_at: NOW, payment_method: method), registrar: true), method
    end
  end

  # Saving is checked too, against the registration as it was, so a
  # member can't post a change, even one naming another payment method.
  def test_a_member_can_t_save_a_paid_registration
    paid = Sub.new(reader_id: 5, paid_at: NOW, payment_method: "online")
    posted = { "group_ids" => ["2", "3"], "payment_method" => "cheque" }
    assert_nil F.permitted(posted, subscription: paid, current_reader_id: 5, registrar: false)
    assert_equal posted, F.permitted(posted, subscription: paid, current_reader_id: 8, registrar: true)
    unpaid = Sub.new(reader_id: 5, paid_at: nil, payment_method: "online")
    assert_equal posted, F.permitted(posted, subscription: unpaid, current_reader_id: 5, registrar: false)
  end

  # A member sets only the member form's fields, and only on their own
  # registration; a registrar also sets the payment and member details.
  def test_who_may_set_what
    posted = { "reader_id" => "5", "single_or_couple" => "couple", "paid_amount" => "500", "paid_at" => "2027-01-01",
               "reader_attributes" => { "email" => "x" }, "levy" => "0", "notes" => "n" }
    own = Sub.new(reader_id: 5)
    assert_equal({ "reader_id" => "5", "single_or_couple" => "couple", "notes" => "n" },
                 F.permitted(posted, subscription: own, current_reader_id: 5, registrar: false))
    assert_nil F.permitted(posted, subscription: own, current_reader_id: 6, registrar: false), "another reader's registration"
    assert_equal posted.except("levy"), F.permitted(posted, subscription: own, current_reader_id: 8, registrar: true)
    assert_equal({ "notes" => "n" }, F.permitted({ notes: "n" }, subscription: own, current_reader_id: 5, registrar: false))
  end

  def test_a_blank_paid_amount_is_none
    sub = Sub.new(reader_id: 5, single_or_couple: "single", payment_method: "cheque", paid_amount: nil, group_ids: ["3"], partner_group_ids: [])
    saved = F.save(sub, {}, groups: Groups.new(GROUP_ROWS, 0), creating: false, current_reader_id: 8, registrar: true, now: NOW)
    assert_nil sub.paid_at
    assert_equal [], saved.join
    assert_equal :conference_group, saved.redirect
  end
end
