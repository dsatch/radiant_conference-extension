require "rails/test_helper"

# What this adds to the page editor's "Add from the site" menu.
class EditorFormsTest < ActionDispatch::IntegrationTest
  include ConferenceSite

  # Stands in for the CKEditor extension, which isn't loaded with its forms here.
  class Editor
    attr_reader :forms, :lists, :tags

    def initialize = (@forms, @lists, @tags = {}, {}, {})
    def form(name, **given) = @forms[name] = given
    def list(name, &block) = @lists[name] = block
    def tag(name, **given) = @tags[name] = given
  end

  def editor = @editor ||= Editor.new.tap { RadiantConference::EditorForms.add(_1) }

  def assert_worded(name)
    words, fields = I18n.t("site_forms.#{name}"), editor.forms[name][:fields]
    assert words.values_at(:name, :about, :said).all?(String), name
    assert_equal fields.keys.sort, words[:fields].keys.sort
    fields.each { |key, field| assert_equal field[:options].keys.sort, words[:fields][key][:options].keys.sort, key if field[:options] }
  end

  test "the conference's form is worded, lists the conferences, and its code shows them" do
    assert_worded "conference"
    assert_equal [[@conference.id, "Conference 2027"]], editor.lists["conferences"].call
    given = editor.forms["conference"]
    settings("conference.registration_open?" => "true")
    shown = given[:fields][:what][:options].transform_values do |code|
      ["", given[:fields][:which][:code].sub("%{value}", @conference.id.to_s)].map do |which|
        @home.reload.send(:parse, given[:code].sub("%{which}", which).sub("%{what}", code))
      end
    end
    assert(shown.values.all? { |current, chosen| current == chosen })
    assert_match "Friday", shown[:programme].first
    assert_match "300", shown[:prices].first
    assert_match "/conference_subscriptions/new", shown[:register].first
  end

  test "its tags are worded for the outline, and the site has them" do
    names = Page.new.tags.map(&:to_s)
    assert editor.tags.any?
    editor.tags.each do |name, given|
      assert names.any? { _1.match?(/\A#{name.gsub(/%\{\w+\}/, "[^:]+")}\z/) }, name
      words = I18n.t(given[:words] || "site_tags.#{name.tr(":", "_")}")
      assert words.is_a?(Hash) && words.values_at(:name, :said).all?(String), name
      assert words[:said_not], name if given[:opposite]
      assert_equal given.fetch(:fields, {}).keys.sort, words.fetch(:fields, {}).keys.sort, name
    end
  end
end
