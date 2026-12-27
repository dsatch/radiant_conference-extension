require "test_helper"
require "json"
require "open3"
require "rbconfig"
require_relative "../support/export_fixtures"

class RegistrationExportsTest < Minitest::Test
  Exports = RadiantConference::RegistrationExports
  NOW = Time.new(2026, 12, 13, 10, 0, 0, "+13:00")
  DATETIME_NOW = DateTime.new(2026, 12, 13, 10, 0, 0, "+13:00")
  GROUPS = [1, 2, 3, 21, 31].freeze

  ROOT = File.expand_path("../..", __dir__)

  # Runs the old Rails 2.3 controller and group admin code in a separate
  # Ruby, with Rails, the spreadsheet library and CSV stubbed: spreadsheet
  # rows keep their values until the end, as the library did, and CSV rows
  # are copied when added. Returns every download as JSON.
  def old_downloads
    script = <<~'RUBY'
      require "json"
      require "date"
      root, now_s = ARGV
      NOW = Time.at(now_s.to_i).localtime("+13:00")
      class Object; def try(m, *a) = send(m, *a); def blank? = respond_to?(:empty?) ? (respond_to?(:strip) ? strip.empty? : empty?) : !self; end
      class NilClass; def try(*) = nil; def blank? = true; end
      class Time; def self.now = NOW; end
      class DateTime; def self.now = DateTime.new(2026, 12, 13, 10, 0, 0, "+13:00"); end
      module Kernel; alias_method :old_require, :require; def require(name) = name == "spreadsheet" ? true : old_require(name); end
      module Spreadsheet
        class Workbook
          attr_reader :sheet
          def create_worksheet(*) = @sheet = Sheet.new
          def write(*) = nil
        end
        class Sheet
          def rows = @rows ||= []
          def row(i) = rows[i] ||= []
        end
      end
      class FasterCSV
        def self.generate
          rows = []
          collector = Object.new
          collector.define_singleton_method(:<<) { |row| rows << row.map { |v| v.is_a?(String) ? v.dup : v } }
          yield collector
          rows
        end
      end
      class Tempfile; def initialize(*) = nil; def path = "/dev/null"; end
      require File.join(root, "test/support/export_fixtures")
      $fixture = nil
      module Conference; end
      class Group
        def self.conference_groups_holder = $fixture[:holder]
        def self.conference_groups = []
        def self.find(id) = $fixture[:groups].fetch(id.to_i)
      end
      ExportFixtures::Group.class_eval { def is_conference_group? = true }
      class Reader; def self.in_groups(*) = $fixture[:readers]; end
      class Format
        def initialize(wanted) = @wanted = wanted
        def method_missing(name, *) = (yield if name == @wanted)
        def respond_to_missing?(*) = true
      end
      module Controller
        attr_accessor :params, :result
        def respond_to = yield(Format.new(@wanted))
        def headers = @headers ||= {}
        def render(text: nil, **) = @result = { "rows" => text, "filename" => headers["Content-Disposition"][/filename="(.*)"/, 1] }
        def send_file(_, filename:) = @result = { "rows" => @book_rows, "filename" => filename }
        def action_name = "index"
        def want(format) = (@wanted = format; self)
      end
      # The spreadsheet's rows, read when send_file runs.
      Spreadsheet::Workbook.prepend(Module.new { def create_worksheet(*) = super.tap { |s| $sheet = s } })
      class ReaderActionController
        include Controller
        def self.method_missing(*) = nil
        def self.respond_to_missing?(*) = true
        def send_file(_, filename:) = @result = { "rows" => $sheet.rows, "filename" => filename }
      end
      class BranchAdminController
        include Controller
        def self.alias_method_chain(target, feature)
          alias_method "#{target}_without_#{feature}", target
          alias_method target, "#{target}_with_#{feature}"
        end
        def edit = nil
        def index = nil
        def require_branch_secretary = nil
        def render_csv_of_readers = nil
        def render_xls_of_readers = nil
        def send_file(_, filename:) = @result = { "rows" => $sheet.rows, "filename" => filename }
      end
      # The old code's CSV branch renders FasterCSV.generate's result as text.
      load File.join(root, "legacy/app/controllers/conference_subscriptions_controller.rb")
      load File.join(root, "legacy/lib/conference/branch_admin_extension.rb")
      BranchAdminController.send(:include, Conference::BranchAdminExtension)

      out = {}
      %i[xls csv].each do |format|
        $fixture = ExportFixtures.build
        c = ConferenceSubscriptionsController.new.want(format)
        c.index
        out["all_#{format}"] = c.result
      end
      [1, 2, 3, 21, 31].each do |gid|
        %i[csv xls].each do |format|
          $fixture = ExportFixtures.build
          c = BranchAdminController.new.want(format)
          c.params = { group_id: gid }
          readers = $fixture[:readers].select { |r| r.groups.map(&:id).include?(gid) }
          $fixture[:groups].fetch(gid).define_singleton_method(:readers) { readers }
          c.index
          out["group_#{gid}_#{format}"] = c.result
        end
      end
      puts JSON.generate(out)
    RUBY
    out, err, status = Open3.capture3(RbConfig.ruby, "-E", "UTF-8:UTF-8", "-e", script, ROOT, NOW.to_i.to_s)
    assert status.success?, err
    JSON.parse(out.force_encoding(Encoding::UTF_8))
  end

  def new_downloads
    out = {}
    fixture = ExportFixtures.build
    readers = Exports.registered(fixture[:readers])
    out["all_xls"] = Exports.all_xls(readers, number_column: "nzffa_membership_id", holder: fixture[:holder], count: Exports.count(readers), now: NOW)
    fixture = ExportFixtures.build
    readers = Exports.registered(fixture[:readers])
    out["all_csv"] = Exports.all_csv(readers, number_column: "nzffa_membership_id", holder: fixture[:holder], count: Exports.count(readers), now: DATETIME_NOW)
    GROUPS.each do |gid|
      %w[csv xls].each do |format|
        fixture = ExportFixtures.build
        group = fixture[:groups].fetch(gid)
        readers = Exports.registered(fixture[:readers].select { |r| r.groups.map(&:id).include?(gid) })
        out["group_#{gid}_#{format}"] =
          if format == "csv"
            Exports.group_csv(readers, number_column: "nzffa_membership_id", group:, holder: fixture[:holder], now: DATETIME_NOW)
          else
            Exports.group_xls(readers, number_column: "nzffa_membership_id", group:, holder: fixture[:holder], count: Exports.group_count(readers, group), now: NOW)
          end
      end
    end
    JSON.parse(JSON.generate(out.transform_values { |d| { "rows" => d[:rows], "filename" => d[:filename] } }))
  end

  # The old downloads with the four fixes applied: a partner's CSV row
  # leaves the amount blank, a partner's group XLS row lists the partner's
  # own days and options, and the group CSV's name ends in .csv. (The
  # fourth fix, not changing the payment method in place, leaves the
  # downloads the same.)
  def old_downloads_fixed
    partners = ExportFixtures.build[:readers].filter_map(&:conference_subscription).select(&:couple?)
      .to_h { |sub| [sub.partner_name, sub.partner_registered_for_groups.map(&:name).join(", ")] }
    old_downloads.to_h do |key, download|
      rows = download["rows"].map do |row|
        next row unless partners.key?(row[1])
        row = row.dup
        row[8] = "" if key.end_with?("_csv")
        row[14] = partners[row[1]] if key.start_with?("group_") && key.end_with?("_xls")
        row
      end
      filename = download["filename"]
      filename += ".csv" if key.start_with?("group_") && key.end_with?("_csv")
      [key, { "rows" => rows, "filename" => filename }]
    end
  end

  def test_every_download_matches_the_old_code_apart_from_the_fixes
    old = old_downloads_fixed
    new = new_downloads
    assert_equal 12, old.size
    assert_equal old.keys.sort, new.keys.sort
    old.each_key { |key| assert_equal old[key], new[key], key }
  end

  def test_all_registrations_download
    fixture = ExportFixtures.build
    readers = Exports.registered(fixture[:readers])
    assert_equal 5, readers.size, "a reader without a registration is left out"
    assert_equal 8, Exports.count(readers), "a couple counts as two"
    xls = Exports.all_xls(readers, number_column: "nzffa_membership_id", holder: fixture[:holder], count: 8, now: NOW)
    assert_equal "All conference subscriptions (8)-2026-12-13.xls", xls[:filename]
    assert_equal ["All conference subscriptions (8) - downloaded 2026-12-13"], xls[:rows][0]
    assert_equal 2 + 8, xls[:rows].size, "a title, a heading and a row per person"
    sam = xls[:rows].find { |row| row[1] == "Sam Smith" }
    assert_equal ["", "Dinner"], [sam[8], sam[14][/Dinner/]]
  end

  def test_online_payments_show_the_registration_number_without_changing_it
    fixture = ExportFixtures.build
    readers = Exports.registered(fixture[:readers])
    xls = Exports.all_xls(readers, number_column: "nzffa_membership_id", holder: fixture[:holder], count: 8, now: NOW)
    jo, sam = xls[:rows].select { |row| row[0] == 102 }
    assert_equal ["online (6)", "online (6)"], [jo[6], sam[6]]
    assert_equal "online", readers[1].conference_subscription.payment_method
    csv = Exports.group_csv(readers, number_column: "nzffa_membership_id", group: fixture[:groups][1], holder: fixture[:holder], now: DATETIME_NOW)
    jo, sam = csv[:rows].select { |row| row[0] == 102 }
    assert_equal ["online (6)", "online (6)"], [jo[6], sam[6]]
    assert_equal "online", readers[1].conference_subscription.payment_method
  end

  def test_partner_rows
    fixture = ExportFixtures.build
    readers = Exports.registered(fixture[:readers].select { |r| r.groups.map(&:id).include?(2) })
    day1 = fixture[:groups][2]
    xls = Exports.group_xls(readers, number_column: "nzffa_membership_id", group: day1, holder: fixture[:holder], count: Exports.group_count(readers, day1), now: NOW)
    kim = xls[:rows].find { |row| row[1] == "Kim Tait" }
    assert_equal ["", "Day 1, Mill tour"], [kim[8], kim[14]], "the partner's own days and options"
    csv = Exports.group_csv(readers, number_column: "nzffa_membership_id", group: day1, holder: fixture[:holder], now: DATETIME_NOW)
    bo, kim = csv[:rows].select { |row| row[0] == 103 }
    assert_equal [[240, "Day 1"], ["", "Day 1, Mill tour"]], [[bo[8], bo[14]], [kim[8], kim[14]]], "the amount once, on the member's row"
  end

  def test_csv_amounts_add_up
    fixture = ExportFixtures.build
    readers = Exports.registered(fixture[:readers])
    csv = Exports.all_csv(readers, number_column: "nzffa_membership_id", holder: fixture[:holder], count: 8, now: DATETIME_NOW)
    paid = readers.sum { |r| r.conference_subscription.paid_amount.to_i }
    assert_equal paid, csv[:rows].drop(1).sum { |row| row[8].to_i }
  end

  def test_group_csv_file_name
    fixture = ExportFixtures.build
    csv = Exports.group_csv([], number_column: "nzffa_membership_id", group: fixture[:groups][2], holder: fixture[:holder], now: DATETIME_NOW)
    assert_equal "Day 1_index_2026-12-13T10:00:00+13:00.csv", csv[:filename]
  end
end
