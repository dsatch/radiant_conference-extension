require "test_helper"
require "json"
require "open3"
require "rbconfig"
require "time"
require_relative "../support/status_fixtures"

class RegistrarPagesTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  P = RadiantConference::RegistrarPages

  Group = Struct.new(:id, :name, :ancestry, :position)
  Subscription = Struct.new(:id, :single_or_couple, :paid_at, :payment_method, :group_ids, :partner_group_ids,
                            :member_name, :partner_name, :paid_amount, :notes)
  Reader = Struct.new(:id, :forename, :surname, :email, :phone, :mobile, :postal_address_array, :conference_subscription) do
    def name = "#{forename} #{surname}"
    def nzffa_membership_id = 1000 + id
  end

  SURNAMES = { 5 => "Ngata", 6 => "Brown", 7 => "Adams", 8 => "Zane", 9 => "Brown", 10 => nil }.freeze

  # The fixture registrations, each with a reader. Two share a surname,
  # one has none, one gives the member's own name, and one has no phone.
  def self.rows
    StatusFixtures::SUBSCRIPTIONS.map do |row|
      id = row[0]
      paid_at = row[2] && Time.parse("#{row[2]}T09:30:00Z")
      { "id" => id, "forename" => "Pat#{id}", "surname" => SURNAMES[id], "email" => "p#{id}@example.nz",
        "phone" => (id == 7 ? "" : "07 555 00#{id}"), "mobile" => (id.even? ? "021 00#{id}" : nil),
        "address" => ["#{id} Pine Road", "Taupo"],
        "sub" => [id, row[1], paid_at&.iso8601, row[3], row[4], row[5], (id == 6 ? "Patricia" : ""),
                  "Partner #{id}", [450, 1250, 0, 90, 0, 75][id - 5], "Notes #{id}"] }
    end
  end
  ROWS = rows.freeze

  def groups = @groups ||= StatusFixtures::GROUPS.map { Group.new(*_1) }
  def holder = groups.first

  def readers
    ROWS.map do |r|
      s = Subscription.new(*r["sub"]).tap { _1.paid_at = _1.paid_at && Time.parse(_1.paid_at) }
      Reader.new(r["id"], r["forename"], r["surname"], r["email"], r["phone"], r["mobile"], r["address"], s)
    end
  end

  # Renders the old pages in a separate Ruby: the HAML views with the old
  # ConferenceSubscription model and a stubbed group tree, given the
  # readers in each group as the old pages found them (every group and
  # partner group of a paid registration, as the registrar's payment
  # joined them). Also runs the old invite action. Gives each table row's
  # cell texts.
  def old(pages)
    script = <<~'RUBY'
      require "json"; require "time"; require "haml"
      root, input = ARGV[0], JSON.parse(ARGV[1])
      module ActiveRecord; class Base
        def self.method_missing(*) = nil
        def self.respond_to_missing?(*) = true
      end; end
      G = Struct.new(:id, :name, :ancestry, :position) do
        def ancestor_ids = ancestry.to_s.split("/").map(&:to_i)
        def parent_id = ancestor_ids.last
        def parent = parent_id && Group.find(parent_id)
        def ancestors = ancestor_ids.map { Group.find(_1) }
        def is_conference_group? = (ancestors << self).include?(Group.conference_groups_holder)
        def is_conference_day_option? = is_conference_group? && parent && !parent.parent_id.nil?
        def children = Children.new(self)
        def readers = $readers.select { |r| r.groups.include?(self) }
      end
      class Children
        def initialize(p) = @p = p
        def find_all_by_id(ids) = Group.find_all_by_id(ids).select { _1.parent_id == @p.id }
      end
      class Group
        def self.all = $groups.values
        def self.ordered(l) = l.sort_by { [_1.position, _1.id] }
        def self.find(ids) = ids.is_a?(Array) ? ordered(ids.map { find(_1) }) : $groups.fetch(ids.to_i)
        def self.find_all_by_id(ids, options = {})
          ids = Array(ids).map { _1.respond_to?(:id) ? _1.id : _1.to_i }
          sql, value = options[:conditions]
          l = all.select { ids.include?(_1.id) }
          l = l.select { |g| sql == "ancestry = ?" ? g.ancestry == value : g.ancestry.to_s.start_with?(value.delete("%")) } if sql
          ordered(l)
        end
        def self.conference_groups_holder = $groups[1]
        def self.conference_groups = all.select { _1.parent_id == 1 }
      end
      load File.join(root, "legacy/app/models/conference_subscription.rb")
      class ConferenceSubscription
        attr_accessor :id, :single_or_couple, :paid_at, :payment_method, :group_ids, :partner_group_ids, :member_name,
                      :partner_name, :paid_amount, :notes
        def initialize(a) = (@id, @single_or_couple, @paid_at, @payment_method, @group_ids, @partner_group_ids, @member_name,
                             @partner_name, @paid_amount, @notes = a)
      end
      class String; def blank? = strip.empty?; def present? = !blank?; end
      class NilClass; def blank? = true; def present? = false; def try(*) = nil; end
      class Object; def try(m, *a) = send(m, *a); end
      R = Struct.new(:id, :forename, :surname, :email, :phone, :mobile, :postal_address_array, :conference_subscription, :groups) do
        def name = "#{forename} #{surname}"
        def nzffa_membership_id = 1000 + id
      end
      $groups = input["groups"].to_h { |r| [r[0], G.new(*r)] }
      $readers = input["rows"].map do |r|
        s = ConferenceSubscription.new(r["sub"].dup.tap { _1[2] = _1[2] && Time.parse(_1[2]) })
        joined = s.paid_at ? (s.group_ids + s.partner_group_ids).map(&:to_i).uniq.map { $groups[_1] } : []
        R.new(r["id"], r["forename"], r["surname"], r["email"], r["phone"], r["mobile"], r["address"], s, joined)
      end
      class Scope
        attr_accessor :params
        def link_to(text, *) = text.to_s
        def link_to_unless_current(text, *) = text.to_s
        def raw(s) = s
        def url_for(*) = "u"
        def method_missing(name, *) = name.to_s.end_with?("_path") ? "p" : super
        def respond_to_missing?(n, *) = n.to_s.end_with?("_path") || super
        def form_tag(*) = yield
        def label_tag(_, t) = t
        def text_field_tag(*) = ""
        def submit_tag(*) = ""
        def conference_group = Group.conference_groups_holder
        def number_to_currency(n) = n && "$#{n.to_s.reverse.scan(/\d{1,3}/).join(",").reverse}.00"
      end
      def rows(html)
        html.scan(%r{<tr>(.*?)</tr>}m).map do |(tr)|
          tr.scan(%r{<td[^>]*>(.*?)</td>}m).map { |(td)| td.gsub(%r{<br\s*/?>}, " ").gsub(/<[^>]+>/, " ").gsub("&lt;", "<").gsub("&gt;", ">").gsub("&quot;", '"').split.join(" ") }
        end
      end
      render = ->(view, scope) { Haml::Template.new(escape_html: false) { File.read(File.join(root, "legacy/app/views", view)) }.render(scope) }
      out = input["pages"].map do |page|
        scope = Scope.new
        scope.params = { group_id: page["group"] }
        case page["page"]
        when "all"
          readers = $readers.select { |r| (r.groups & ([Group.conference_groups_holder] + Group.conference_groups)).any? }.select(&:conference_subscription)
          scope.instance_variable_set(:@readers, readers)
          scope.instance_variable_set(:@count, readers.map { _1.conference_subscription.couple? ? 2 : 1 }.sum)
          html = render.("conference_subscriptions/index.html.haml", scope)
          { "heading" => html[%r{<h2>(.*?)</h2>}m, 1].split.join(" "), "rows" => rows(html) }
        when "group"
          g = $groups[page["group"]]
          readers = g.readers.select(&:conference_subscription)
          count = readers.map { |r| r.conference_subscription.has_group?(g.id) && r.conference_subscription.partner_has_group?(g.id) ? 2 : 1 }.sum
          scope.instance_variable_set(:@group, g)
          scope.instance_variable_set(:@readers, readers)
          scope.instance_variable_set(:@count, count)
          html = render.("branch_admin/index_for_conference.html.haml", scope)
          { "heading" => html[%r{<h2>(.*?)</h2>}m, 1].split.join(" "), "rows" => rows(html) }
        when "email"
          readers = $readers.select { |r| (r.groups & ([Group.conference_groups_holder] + Group.conference_groups)).any? }.select(&:conference_subscription)
          scope.instance_variable_set(:@readers, readers)
          html = render.("conference_subscriptions/email.html.haml", scope)
          { "list" => html.scan(%r{<p>(.*?)</p>}m).last.first.strip.gsub("&lt;", "<").gsub("&gt;", ">") }
        when "invite"
          scope.params = page["params"].transform_keys(&:to_sym)
          scope.instance_variable_set(:@readers, page["found"]&.map { |id| $readers.find { _1.id == id } })
          html = render.("conference_subscriptions/invite.html.haml", scope)
          { "rows" => rows(html) }
        end
      end
      puts JSON.generate(out)
    RUBY
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", script, ROOT, JSON.generate(groups: StatusFixtures::GROUPS, rows: ROWS, pages:))
    assert status.success?, err
    JSON.parse(out)
  end

  # A new row as the old page's cells.
  def cells(row, links:)
    [row.member_id.to_s, row.name, row.email, row.phone_lines.join(" "), row.address_lines.join(" "),
     row.registered_for.map(&:name).join(", "), row.paid_by.to_s, row.paid_on.to_s, row.levy.to_s, row.notes.to_s,
     links.call(row)].map { _1.split.join(" ") }
  end

  def test_all_registrations_match_the_old_page
    old_page = old([{ "page" => "all" }]).first
    page = P.all(readers, groups:, holder:)
    assert_equal old_page["heading"], page.heading
    assert_equal old_page["rows"], page.rows.map { cells(_1, links: ->(r) { r.delete ? "Edit Delete Receipt" : "Edit Receipt" }) }
  end

  # Registration 10 says "Couple", which isn't taken as a couple, yet has
  # partner options (32 and day 1, 2). The old page listed its reader in
  # those groups, as the registrar's payment joined them; now they're not
  # listed there.
  def test_each_group_s_registrants_match_the_old_page
    conference = groups.select { RadiantConference::RegistrationStatus.conference_group?(_1, holder) }
    olds = old(conference.map { { "page" => "group", "group" => _1.id } })
    conference.zip(olds).each do |g, o|
      page = P.group(readers, g, groups:, holder:)
      new_rows = page.rows.map { cells(_1, links: ->(r) { r.delete ? "Edit Delete Receipt" : "Edit Receipt" }) }
      if [2, 32].include?(g.id)
        assert_equal o["rows"].reject { _1.first == "1010" }, new_rows, "group #{g.id}"
        assert o["rows"].any? { _1.first == "1010" }
        assert_equal o["heading"].sub(/\((\d+)\)/) { "(#{$1.to_i - 1})" }, page.heading
      else
        assert_equal [o["heading"], o["rows"]], [page.heading, new_rows], "group #{g.id}"
      end
    end
  end

  # A registration for the whole conference, with no days chosen, is
  # listed: the old page found its reader in the conference group.
  def test_a_registration_for_the_conference_alone_is_listed
    whole = Reader.new(11, "Lee", "Kahu", "l@example.nz", "", nil, [],
                       Subscription.new(11, "single", Time.utc(2026, 11, 6), "cheque", [1], [], "", nil, 300, nil))
    assert_equal ["1011"], P.all([whole], groups:, holder:).rows.map { _1.member_id.to_s }
    assert_equal %("Lee Kahu" <l@example.nz>), P.email_list([whole], groups:, holder:)
  end

  def test_the_email_list_matches_the_old_page
    assert_equal old([{ "page" => "email" }]).first["list"], P.email_list(readers, groups:, holder:)
  end

  # The search results, for readers the controller found.
  def test_member_search_results_match_the_old_page
    found = [7, 5, 9, 6]
    o = old([{ "page" => "invite", "params" => { "name" => "Pat" }, "found" => found }]).first
    results = P.found(readers.select { found.include?(_1.id) }.sort_by { found.index(_1.id) }, groups:, holder:)
    # Registered for lists each day followed by its options, both people's,
    # where the old page listed the reader's conference groups in no set
    # order, with Bus, an option's own child group, among them.
    sorted = ->(rows) { rows.map { |r| r.dup.tap { _1[3] = (_1[3].split(", ") - ["Bus"]).sort } } }
    assert_equal sorted.(o["rows"]), sorted.(results.map { [_1.member_id.to_s, _1.name, _1.email, _1.registered_for, "Edit"] })
    assert_equal "Day 2, Mill tour, Forest walk, Day 1, Dinner, Field trip", results.find { _1.reader.id == 6 }.registered_for
    assert_equal [], P.found(nil, groups:, holder:), "nothing searched for"
  end

  def test_secretaries_go_to_the_member_search_only_with_a_current_conference_and_as_registrars
    holder = Struct.new(:homepage)
    # A home page: published or not, and its registrar_access_reader_ids
    # field's content, if it has the field.
    page = Struct.new(:published?, :registrars) do
      def field(name) = (Struct.new(:content).new(registrars) if name == "registrar_access_reader_ids" && registrars)
    end
    listed = page.new(true, "12, 7,30")
    assert_equal "/conference_subscriptions/invite/", P.invite_path(holder.new(listed), reader_id: 7)
    assert_equal "/conference_subscriptions/invite/", P.invite_path(holder.new(listed), reader_id: 30)
    assert_nil P.invite_path(holder.new(listed), reader_id: 8), "not a registrar"
    assert_nil P.invite_path(holder.new(page.new(true, nil)), reader_id: 7), "no registrars listed"
    assert_nil P.invite_path(holder.new(page.new(false, "7")), reader_id: 7), "the conference page isn't published"
    assert_nil P.invite_path(holder.new(nil), reader_id: 7), "the conference group has no page"
    assert_nil P.invite_path(nil, reader_id: 7), "no conference group"
  end

  def test_only_registrars_open_the_member_search_and_email_list
    old = File.read(File.join(ROOT, "legacy/app/controllers/conference_subscriptions_controller.rb"))
    old_only = old[/before_filter :require_registrar_access, :only => \[([^\]]*)\]/, 1].scan(/:(\w+)/).flatten.map(&:to_sym)
    assert_equal %i[index destroy], old_only
    assert_includes old, %(flash[:error] = "#{P::DENIED}")
    # The old pages, apart from the member search and email list, as before.
    %i[index destroy invite new create edit update receipt email pay_online payment_finished].each do |action|
      assert P.allowed?(action, registrar: true), action
      assert_equal !%i[invite email].include?(action) && !old_only.include?(action), P.allowed?(action.to_s, registrar: false), action
    end
  end

  def test_what_to_search_by
    s = P.search({ "nzffa_id" => " ", "name" => "Pat", "email" => "" })
    assert_equal [nil, :name, "Pat"], [s.member_id, s.field, s.term]
    s = P.search({ nzffa_id: "1005", name: "Pat", email: "p5@" })
    assert_equal ["1005", :email, "p5@"], [s.member_id, s.field, s.term], "the email search replaced the name search"
    s = P.search({})
    assert_equal [nil, nil, nil], [s.member_id, s.field, s.term]
  end
end
