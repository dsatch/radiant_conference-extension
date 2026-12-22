require "test_helper"
require "json"
require "open3"
require "rbconfig"
require "time"
require_relative "../support/status_fixtures"

class ReceiptTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  R = RadiantConference::Receipt

  Group = Struct.new(:id, :name, :ancestry, :position)
  Subscription = Struct.new(:id, :single_or_couple, :paid_at, :payment_method, :group_ids, :partner_group_ids, :paid_amount,
                            :created_at, :notes, :first_conference, :pickups_from_to_conference, :pickup_from_incoming_flight,
                            :do_not_publish_contact_details)
  Reader = Struct.new(:forename, :surname, :postal_address_array)
  Organisation = Struct.new(:name, :postal_address_lines, :phone, :fax, :contact_email, :website, :tax_label, :tax_number, :logo_url)

  def groups = @groups ||= StatusFixtures::GROUPS.map { Group.new(*_1) }
  def holder = groups.first
  def reader = Reader.new("Jo", "Bloggs", ["12 Pine Road", "RD 2", "Taupo 3378"])
  # The membership invoice's details, which the conference settings
  # override for NZFFA.
  def organisation = Organisation.new("New Zealand Farm Forestry Association (Inc)", ["PO Box 10349", "Waterloo Quay", "Wellington 6140"],
                                      "+64 4 472 0432", nil, "admin@nzffa.org.nz", "https://www.nzffa.org.nz", "GST#", "13-843-503", nil)
  def settings = R::NZFFA_SETTINGS.merge("conference.receipt_label_hotel" => "Staying at:",
                                         "conference.receipt_label_flight_pickup" => "Pick up from:")

  # Each paid registration from the fixtures, with its receipt's other
  # answers set in turn.
  def subscriptions
    StatusFixtures::SUBSCRIPTIONS.filter_map.with_index do |row, i|
      next unless row[2]

      row = row.dup.tap { _1[2] = Time.parse("#{_1[2]}T10:00:00Z") }
      Subscription.new(*row, [450, 1250, 0, nil][i % 4] || 75, Time.utc(i.odd? ? 2025 : 2026, 10, 2), "Vegetarian. Next of kin: Sam", i.even?,
                       (["Lake Hotel", "", nil][i % 3]), ([nil, "NZ123 at 9am", ""][i % 3]), i.odd?)
    end
  end

  # Renders the old receipt.html.erb in a separate Ruby, with the records
  # and Radiant stubbed, and gives its text, one line per line or <br>.
  def old_text
    script = <<~'RUBY'
      require "json"; require "erb"; require "time"
      data = JSON.parse(ARGV[1])
      G = Struct.new(:id, :name, :ancestry, :position) do
        def ids = ancestry.to_s.split("/").map(&:to_i)
        def is_conference_group? = (ids + [id]).include?(1)
        def is_conference_day_option? = is_conference_group? && !ids.empty? && ids.size >= 2
        def parent = ids.last && $groups[ids.last]
      end
      $groups = data["groups"].to_h { |r| [r[0], G.new(*r)] }
      module Radius; class Parser; def initialize(*) = nil; def parse(s) = s; end; end
      class PageContext; def initialize(*) = nil; end
      class Page; def self.root = nil; end
      module Radiant; Config = JSON.parse(ARGV[1])["settings"]; end
      def number_to_currency(n)
        return nil if n.nil?
        u, c = format("%.2f", n.to_f).split(".")
        "$#{u.reverse.scan(/\d{1,3}/).join(",").reverse}.#{c}"
      end
      template = ERB.new(File.read(File.join(ARGV[0], "legacy/app/views/conference_subscriptions/receipt.html.erb")))
      out = data["subs"].map do |s|
        rd = Struct.new(:forename, :surname, :postal_address_array, :nzffa_membership_id, :groups)
                   .new("Jo", "Bloggs", ["12 Pine Road", "RD 2", "Taupo 3378"], 4321,
                        s["joined"].map { $groups.fetch(_1) })
        sub = Struct.new(:reader, :paid_amount, :created_at, :paid_at, :first_conference, :pickups_from_to_conference,
                         :pickup_from_incoming_flight, :do_not_publish_contact_details, :notes)
                    .new(rd, s["paid_amount"], Time.parse(s["created_at"]), Time.parse(s["paid_at"]), s["first_conference"],
                         s["hotel"], s["flight"], s["dnp"], s["notes"])
        @subscription = sub
        html = template.result(binding)
        html.gsub(%r{<style>.*?</style>}m, "").gsub(%r{<br\s*/?>}, "\n").gsub(/<[^>]+>/, "\n").lines.map(&:strip).reject(&:empty?)
      end
      puts JSON.generate(out)
    RUBY
    subs = subscriptions.map do |s|
      { joined: (s.group_ids + s.partner_group_ids).map(&:to_i).uniq.sort_by { |id| g = groups.find { _1.id == id }; [g.position, g.id] },
        paid_amount: s.paid_amount, created_at: s.created_at.iso8601, paid_at: s.paid_at.iso8601, first_conference: s.first_conference,
        hotel: s.pickups_from_to_conference, flight: s.pickup_from_incoming_flight, dnp: s.do_not_publish_contact_details, notes: s.notes }
    end
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", script, ROOT,
                                      JSON.generate(groups: StatusFixtures::GROUPS, subs:, settings: settings.except(*R::NZFFA_SETTINGS.keys)))
    assert status.success?, err
    JSON.parse(out)
  end

  def receipt(sub) = R.build(sub, reader:, member_id: 4321, settings:, organisation:, groups:, holder:)

  # The new receipt's text in the old layout's order.
  def text(c)
    i = c.issuer
    [i.name, c.title, *i.postal_address_lines, "Tel #{i.phone}", "Fax #{i.fax}", i.email, i.website, c.tax_line,
     c.check_details, c.member_name, *c.address_lines,
     *c.heads.flat_map { |h| [h.name, *h.choices.flat_map { [_1.label, _1.name] }] },
     c.total_label, c.total, c.invoice_number, c.tax_line, c.paid_on, *c.extras, c.notes_heading, c.notes].compact.map(&:strip)
  end

  # The choices, as head => its options, for comparing old and new.
  def choices(lines)
    start = lines.index("Taupo 3378") + 1
    section = lines[start...lines.index("GST Inclusive Total:")]
    section.slice_before { !_1.end_with?("choice:") && !section[section.index(_1) - 1].to_s.end_with?("choice:") }
           .to_h { |head, *rest| [head, rest.each_slice(2).map(&:last).sort] }
  end

  def without_choices(lines)
    lines[0..lines.index("Taupo 3378")] + lines[lines.index("GST Inclusive Total:")..]
  end

  # The same receipt as before, apart from the choices' labels and order,
  # and the tax number under the total, which now reads as at the top.
  def test_receipts_match_the_old_view
    old_text.zip(subscriptions).each do |old, sub|
      new = text(receipt(sub))
      assert_equal 1, old.count("GST No. 076-367-043")
      assert_equal without_choices(old).map { _1 == "GST No. 076-367-043" ? "GST# 76-367-043" : _1 }, without_choices(new),
                   "registration #{sub.id}"
      if sub.id == 10
        assert_equal({ "Day 2" => ["Forest walk", "Mill tour"], "Day 1" => [] }, choices(old))
        assert_equal({ "Day 2" => ["Mill tour"] }, choices(new), "not taken as a couple, so no partner options")
      else
        assert_equal choices(old), choices(new), "registration #{sub.id}"
      end
    end
  end

  def test_partner_choices_are_labelled
    six = receipt(subscriptions.find { _1.id == 6 })
    assert_equal [["Conference 2027", []],
                  ["Day 2", [["Your choice:", "Forest walk"], ["Your partner's choice:", "Mill tour"]]],
                  ["Day 1", [["Your choice:", "Field trip"], ["Your partner's choice:", "Dinner"]]]],
                 six.heads.map { |h| [h.name, h.choices.map { [_1.label, _1.name] }] }
  end

  def test_settings_fall_back_to_the_organisation
    i = R.issuer({ "conference.receipt_tax_number" => "  ", "conference.receipt_phone" => "+64 9 000" }, organisation)
    assert_equal ["New Zealand Farm Forestry Association (Inc)", ["PO Box 10349", "Waterloo Quay", "Wellington 6140"], "+64 9 000",
                  "13-843-503", "https://www.nzffa.org.nz"], [i.name, i.postal_address_lines, i.phone, i.tax_number, i.website]
    c = R.build(subscriptions.first, reader:, member_id: 1, settings: {}, organisation:, groups:, holder:)
    assert_equal ["Conference registration receipt", "Total:", "GST# 13-843-503"], [c.title, c.total_label, c.tax_line]
    assert_nil R.build(subscriptions.first, reader:, member_id: 1, settings: {}, organisation: organisation.dup.tap { _1.tax_number = nil },
                       groups:, holder:).tax_line
  end

  def test_only_a_paid_registration_has_a_receipt
    unpaid = subscriptions.first.dup.tap { _1.paid_at = nil }
    refute R.available?(unpaid)
    assert_raises(ArgumentError) { R.build(unpaid, reader:, member_id: 1, settings:, organisation:, groups:, holder:) }
  end

  def test_money
    assert_equal ["$0.00", "$450.00", "$1,250.00", "$1,234,567.50", nil], [0, 450, 1250, 1_234_567.5, nil].map { R.money(_1) }
  end
end
