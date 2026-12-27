require "rails/test_helper"

# Finishing a conference, starting the next in its groups, and removing one
# from before (Readers → Conference).
class FinishTest < ActionDispatch::IntegrationTest
  include ConferenceSite

  PATH = "/admin/readers/conference".freeze
  Group = RadiantReader::Group
  Membership = RadiantReader::Membership
  Finished = RadiantConference::FinishedConference
  Conference = RadiantConference::Conference
  Asset = RadiantClipped::Asset

  setup do
    @root = @home
    @home = page("Conference 2027", %(<r:conference id="#{@conference.id}"><r:programme /></r:conference>), conference_starts: "2027-03-12", conference_ends: "2027-03-13",
                 conference_venue: "Town hall", registrar_access_reader_ids: @rae.id.to_s)
    @own = page("Photos", "Mine", parent: @home)
    @day_page = page("Friday", "Come along", parent: @home)
    @day_page.groups << @friday
    @conference.update!(homepage: @home)
    @friday.update!(homepage: @day_page)
    @bob = person("Bob", "Brown")
    registered(@ann, partner: @talks, partner_name: "Al Smith").join_groups([@friday.id, @trip.id], only: true)
    registered(@bob, paid: false)
    @saturday.readers << @rae
    log_in
  end

  def log_in
    user("admin", admin: true) unless User.exists?(login: "admin")
    reset!
    post "/admin/login", params: { username_or_email: "admin", password: "password" }
  end

  def page(title, body, parent: @root, **fields)
    Page.create!(title:, slug: title.parameterize, breadcrumb: title, status_id: 100, parent:).tap do |made|
      made.parts.create!(name: "body", content: body)
      fields.each { |name, content| made.fields.create!(name:, content:) }
    end
  end

  def finish(id = @conference.id, typed: "Conference 2027", **more) = post("#{PATH}/#{id}/finish", params: { typed:, **more })
  def rows(asset, sheet = "Registrations") = RadiantConference::SheetFile.read(asset.file.download)[sheet]
  def row(asset, name) = rows(asset)[1].zip(rows(asset).find { _1[1..].include?(name) && _1[2] == name }).to_h
  def everything = [Registration.count, Membership.count, Group.count, Page.pluck(:id, :status_id), Finished.count, Asset.count, Radiant::Config["conference.root_group_id"], Radiant::Config["conference.registration_open?"]]

  test "the page says who hasn't paid, and offers the choices" do
    get PATH
    assert_select "form[action='#{PATH}/#{@conference.id}/finish']"
    get "#{PATH}/#{@conference.id}/finish"
    assert_response :success
    assert_no_match(/translation missing/i, response.body)
    assert_select "#finish_sheet p", "3 people are registered."
    assert_equal ["Bob Brown, $160"], css_select("#unpaid li").map { _1.text.strip }
    assert_equal %w[reuse], css_select("input[name=groups][checked]").map { _1["value"] }
    assert_equal %w[keep], css_select("input[name=pages][checked]").map { _1["value"] }
    ticked = css_select("input[name='page_ids[]']").to_h { [_1["value"].to_i, !_1["checked"].nil?] }
    assert_equal({ @home.id => false, @own.id => false, @day_page.id => true }, ticked, "a page of theirs is below the first")
    get "#{PATH}/#{@conference.id}/spreadsheet"
    assert_equal "application/vnd.ms-excel", response.media_type
  end

  test "nothing happens without the name, or if the spreadsheet can't be read back" do
    before = everything
    ["", "Conference"].each do |typed|
      finish(typed:, groups: "delete")
      assert_response :unprocessable_entity
      assert_select "#finish_problems p", "Type Conference 2027 to confirm."
    end
    stub_method(RadiantConference::SheetFile, :holds?, false) { finish(groups: "reuse") }
    assert_select "#finish_problems p", /couldn't be saved/
    assert_equal before, everything
  end

  test "nothing is changed if any part fails, or someone registers meanwhile" do
    before = everything
    late = -> { registered(person("Late", "Lee")) }
    save = RadiantConference::SheetStore.method(:save)
    stub_method(RadiantConference::SheetStore, :save, ->(sheet) { save.(sheet).tap { late.call } }) { finish(groups: "delete") }
    assert_select "#finish_problems p", /Someone registered or paid/
    Registration.last.destroy
    assert_equal before, everything
    refused = Module.new { def destroy! = raise(ActiveRecord::RecordNotDestroyed, "It's stuck") }
    found = Group.method(:find)
    stub_method(Group, :find, ->(id) { found.(id).tap { |g| g.extend(refused) if id == @conference.id } }) { finish(groups: "delete", pages: "delete", page_ids: [@day_page.id]) }
    assert_select "#finish_problems p", /Nothing has been changed. It's stuck/
    assert_equal before, everything
  end

  test "reusing the groups: the spreadsheet is saved, and they're emptied" do
    @saturday.readers << @bob
    @ann.groups << @other
    message = RadiantReader::Message.create!(subject: "See you Friday", body: "Hi")
    message.groups << @friday
    get "#{PATH}/#{@conference.id}/finish"
    assert_select "#group_messages li", "See you Friday"
    finish(groups: "reuse")
    assert_redirected_to PATH
    assert_equal [0, 5], [Registration.count, Group.where(id: @conference.subtree.map(&:id)).count]
    assert_equal [@other.id], Membership.pluck(:group_id), "only the conference's groups are emptied"
    assert_equal 3, Reader.where(id: [@ann, @bob, @rae].map(&:id)).count
    assert_nil Conference.current
    assert_equal false, Radiant::Config["conference.registration_open?"]
    assert @home.reload.published?

    asset = Asset.last
    assert_equal ["Conference registrations 2027: Conference 2027", "conference-registrations-2027-conference-2027.xls", "staff"], [asset.title, asset.asset_file_name, asset.access]
    ann, al, bob = ["Ann Smith", "Al Smith", "Bob Brown"].map { row(asset, _1) }
    assert_equal ["ann@example.nz", 160, 160, Date.current.iso8601, "Friday, Field trip"], ann.values_at("Email", "To pay", "Paid", "Paid on", "Registered for")
    assert_equal ["Ann Smith", nil, "Friday, Talks"], al.values_at("Partner of", "Paid", "Registered for")
    assert_equal ["not paid", 160, 0], bob.values_at("Paid on", "To pay", "Paid")
    assert_equal ["Rae Jones"], rows(asset, "Not registered")[2..].map { _1[1] }

    reset!
    get asset.address
    refute_equal 200, response.status, "it isn't for visitors"
    sign_in @ann
    get "/account"
    assert_response :success
    get "/conference_subscriptions/new"
    refute_equal 500, response.status
  end

  test "keeping the groups: people and receipts stay, and no name is needed" do
    registration = mine
    finish(typed: "", groups: "keep")
    assert_redirected_to PATH
    assert_equal [2, 4], [Registration.count, Membership.count + 1]
    assert_equal 1, Asset.count
    get PATH
    assert_select "#next_conference form", 1
    assert_select "#next_conference button", "Set up the next conference in new groups"
    assert_select "#past_conferences li", /Conference 2027/
    assert_select "#past_conferences a[href='#{Asset.last.address}']"
    sign_in @ann
    get at(registration, "receipt")
    assert_response :success
  end

  test "deleting the groups, and pages" do
    finish(groups: "delete", pages: "delete", page_ids: [@home.id, @day_page.id])
    assert_select "#finish_problems p", /Tick these too, or untick it: Photos/
    finish(groups: "delete", pages: "delete", page_ids: [@home.id, @day_page.id, @own.id, @root.id])
    assert_redirected_to PATH
    assert_equal [@other.id], Group.pluck(:id)
    assert_equal [@root.id], Page.pluck(:id), "the site's home page isn't one of them"
    assert_equal [0, 0, 1], [Registration.count, Membership.count, Asset.count]
    get PATH
    assert_select "#next_conference", 0
    assert_select "#past_conferences li", 1
    assert_select "#past_conferences li a", { text: "Remove", count: 0 }
  end

  test "deleting the groups closes a private page that's left" do
    finish(groups: "delete", pages: "keep")
    assert_equal [true, false], [@home, @day_page].map { _1.reload.published? }
  end

  test "unpublishing the ticked pages" do
    finish(groups: "keep", typed: "", pages: "unpublish", page_ids: [@home.id, @day_page.id])
    assert_equal [false, true, false], [@home, @own, @day_page].map { _1.reload.published? }
    assert_equal @home.id, @conference.reload.homepage_id
  end

  test "a conference from before can be removed, and its spreadsheet saved again only if it's changed" do
    finish(typed: "", groups: "keep")
    get "#{PATH}/#{@conference.id}/finish"
    assert_select "#finish_sheet p", /saved already/
    assert_select "#finish_groups", 0
    mine(@bob).update!(paid_at: Time.current, paid_amount: 160, updated_at: 1.minute.from_now)
    finish(typed: "conference 2027", pages: "delete", page_ids: [@day_page.id])
    assert_redirected_to PATH
    assert_equal [2, 1, 0], [Asset.count, Finished.count, Registration.count]
    assert_equal 160, row(Asset.order(:id).last, "Bob Brown")["Paid"]
    refute Group.exists?(@conference.id)
    assert_equal [Asset.maximum(:id), nil], Finished.last.then { [_1.asset_id, _1.conference_group_id] }
  end

  test "only a conference can be removed, and only by an administrator" do
    [:get, :post].each do |verb|
      send(verb, "#{PATH}/#{@other.id}/finish", params: { typed: "Waikato" })
      assert_response :not_found
    end
    user("writer", designer: true)
    reset!
    post "/admin/login", params: { username_or_email: "writer", password: "password" }
    finish(groups: "delete")
    get "#{PATH}/#{@conference.id}/spreadsheet"
    assert_redirected_to "/admin/pages"
    assert Group.exists?(@conference.id)
  end

  test "without somewhere private to keep it, the spreadsheet is downloaded first" do
    stub_method(RadiantConference::SheetStore, :available?, false) do
      get "#{PATH}/#{@conference.id}/finish"
      assert_select "a[href='#{PATH}/#{@conference.id}/spreadsheet']", "Download the spreadsheet"
      finish(groups: "reuse")
      assert_select "#finish_problems p", /Download the spreadsheet first/
      assert_equal 2, Registration.count
      finish(groups: "reuse", downloaded: "1")
      assert_redirected_to PATH
      assert_equal [0, 0], [Registration.count, Asset.count]
      get PATH
      assert_response :success
    end
  end

  test "a registration whose reader's account has gone is in the spreadsheet too" do
    mine(@bob).update!(member_name: "Bob B")
    Reader.where(id: @bob.id).delete_all
    finish(groups: "reuse")
    assert_redirected_to PATH
    assert_equal 160, row(Asset.last, "Bob B")["To pay"]
    assert_equal 0, Registration.count
  end

  # The next one.

  def answer(question, go: "next", **params) = put("#{PATH}/guide/#{question}", params: { go:, **params })
  def answers = RadiantConference::GuideAnswers.current.answers
  def start(mode, **more) = post("#{PATH}/guide/start", params: { mode:, **more })
  def list(*rows) = rows.each_with_index.to_h { |row, i| [i.to_s, row] }

  def answer_next(days:, choices: {}, publish: "yes")
    answer "about", name: "Conference 2028", starts: "2028-03-10", ends: "2028-03-10", venue: "Marae", description: ""
    answer "days", days: list(*days)
    answer "choices", days: choices
    answer "booking", booking: "both", early_bird: "no", non_members: "no"
    answer "prices", full: { price: "350" }, fee: "40"
    answer "registrars", registrars: answers["registrars"]
    answer "form", flight: "no", own_receipt: "no"
    answer "pages", registrar_page: "yes", day_pages: "no", publish: publish
    assert_redirected_to "#{PATH}/guide/check"
  end

  test "the next conference in the same groups, with a day and a choice fewer" do
    saturday_page = page("Saturday", "Come along", parent: @home)
    @saturday.update!(homepage: saturday_page)
    finish(groups: "reuse", pages: "unpublish", page_ids: [@home.id, @day_page.id])
    start "reuse"
    assert_redirected_to "#{PATH}/guide/about"
    assert_equal ["Conference 2028", "", "there"], answers.values_at("name", "starts", "home")
    friday, saturday = answers["days"].map { _1["key"] }
    talks = answers["days"][0]["options"].index { _1["name"] == "Talks" }
    trips = { "0" => { name: "Field trip" }, "1" => { name: "Field trip" } }.merge(talks.to_s => { name: "" })
    answer_next(days: [{ key: friday, name: "Friday 10 March" }, { key: saturday, name: "" }], choices: list({ key: friday, options: trips, more: "Soils" }))
    get "#{PATH}/guide/check"
    assert_no_match(/translation missing/i, response.body)
    assert_select "#guide_check_days li", /will be deleted: .*Saturday.*Talks|will be deleted: .*Talks.*Saturday/
    assert_select "#guide_check_days li", { text: /new order/, count: 0 }
    assert_select "#guide_check_pages li", "Conference 2027 will be called Conference 2028"
    assert_select "#guide_check_pages li", /\ASaturday will be unpublished/
    groups = Group.pluck(:id)
    post "#{PATH}/guide/create"
    refute saturday_page.reload.published?
    assert_redirected_to PATH

    assert_equal ["Conference 2028", 350], @conference.reload.then { [_1.name, _1.conference_price] }
    assert_equal ["Friday 10 March"], @conference.children.map(&:name)
    assert_equal ["Field trip", "Soils"], @friday.reload.children.map(&:name)
    refute Group.exists?(@saturday.id) || Group.exists?(@talks.id)
    assert_includes groups, @friday.id
    assert_equal [@conference.id.to_s, false], [Radiant::Config["conference.root_group_id"], Radiant::Config["conference.registration_open?"]]
    home = @home.reload
    assert_equal ["Conference 2028", "conference-2028", true, "2028-03-10", "Marae", @rae.id.to_s],
                 [home.title, home.slug, home.published?, *%w[conference_starts conference_venue registrar_access_reader_ids].map { home.field(_1).content }]
    assert_equal ["Friday 10 March", true], @day_page.reload.then { [_1.title, _1.published?] }
    assert_equal ["Conference registrar"], home.children.where(slug: "registrar").map(&:title)
    assert_nil Finished.last.conference_group_id, "the groups are the new one's"
    get PATH
    assert_select "#next_conference", 0
    assert_select "#past_conferences li", 1
    get "/conference-2028/"
    assert_response :success
  end

  test "Attending and Not attending take their day's new name" do
    attending = group("Attending Saturday", @saturday)
    away = group("Not attending Saturday (Conference 2027)", @saturday)
    group("Soils", attending)
    own = group("Staying home", @friday)
    finish(groups: "reuse")
    start "reuse"
    answer_next(days: answers["days"].map { { key: _1["key"], name: "#{_1["name"]} night" } })
    get "#{PATH}/guide/check"
    assert_response :success
    post "#{PATH}/guide/create"
    assert_equal ["Attending Saturday night", "Not attending Saturday night", "Staying home"], [attending, away, own].map { _1.reload.name }
  end

  test "what's needed for the next one is kept when the page is deleted" do
    finish(groups: "reuse", pages: "delete", page_ids: [@home.id, @day_page.id, @own.id])
    start "reuse"
    assert_equal ["make", ["Rae Jones (#{@rae.id})"]], answers.values_at("home", "registrars")
    answer_next(days: answers["days"].map { { key: _1["key"], name: _1["name"] } }, publish: "no")
    post "#{PATH}/guide/create"
    home = @conference.reload.homepage
    assert_equal ["Conference 2028", false, "Marae", @rae.id.to_s], [home.title, home.published?, home.field("conference_venue").content, home.field("registrar_access_reader_ids").content]
  end

  test "the groups can't be reused once they're gone, in use, or there's another conference" do
    start "reuse"
    assert_response :not_found
    finish(groups: "reuse")
    start "reuse"
    settings("conference.root_group_id" => @other.id.to_s)
    get "#{PATH}/guide/about"
    assert_redirected_to PATH
    start "reuse"
    assert_response :not_found
  end

  test "the next conference in new groups, from one that was kept" do
    attending = group("Attending dinner", dinner = group("Dinner", @conference), extra_levy: 50)
    group("Not attending dinner", dinner)
    band = group("Band", attending)
    finish(typed: "", groups: "keep")
    start "copy", from: @conference.id
    answer_next(days: answers["days"].map { { key: _1["key"], name: _1["name"] } })
    post "#{PATH}/guide/create"
    top = Group.find_by!(name: "Conference 2028")
    assert_equal ["Friday (Conference 2028)", "Saturday (Conference 2028)", "Dinner (Conference 2028)"], top.children.map(&:name)
    there = top.children.last.children.first
    assert_equal ["Attending Dinner (Conference 2028)", ["Band (Conference 2028)"], [band.id]], [there.name, there.children.map(&:name), attending.reload.children.map(&:id)]
    assert_equal [@conference.id, 2], [Finished.last.conference_group_id, Registration.count]
  end

  private

  def stub_method(object, name, answer)
    was = object.method(name)
    object.define_singleton_method(name) { |*args, **more| answer.respond_to?(:call) ? answer.call(*args, **more) : answer }
    yield
  ensure
    object.define_singleton_method(name, was)
  end
end
