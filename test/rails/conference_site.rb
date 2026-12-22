# A conference with a day of two options and a day with none; a member,
# Ann; and a registrar, Rae. Prices: $300 for it all, or $40 a person plus
# $100 and $80 for the days. The field trip costs $20 more (or $15 on top
# of the full conference).
module ConferenceSite
  extend ActiveSupport::Concern
  Registration = RadiantConference::Registration
  Payments = RadiantMembershipManager::OnlinePayments
  Reader = RadiantReader::Reader

  # Remembers what it was asked, and answers as the test says.
  class FakeProvider
    attr_reader :started
    attr_accessor :answer

    def available? = true

    def start(**args)
      (@started ||= []) << args
      Payments::Start.new(url: "https://pay.example/session", id: "s1")
    end

    def result(_params) = answer
  end

  included do
    setup do
      Payments.gateway = @provider = FakeProvider.new
      Layout.create!(name: "Member", content: '<title><r:title /></title><r:content part="signals" /><r:content part="body" />')
      settings("reader.layout" => "Member", "membership.name" => "Tree Growers", "membership.member_id_label" => "Tree number",
               "membership.placeholder_email_domain" => "trees.example.com", "membership.contact_email" => "office@example.nz",
               "membership.website" => "https://trees.example.com")
      @home = Page.create!(title: "Conference", slug: "/", breadcrumb: "Conference", status_id: 100)
      @conference = group("Conference 2027", conference_price: 300, day_registration_fee: 40, homepage_id: @home.id)
      @friday = group("Friday", @conference, conference_price: 100)
      @trip = group("Field trip", @friday, conference_price: 20, extra_levy: 15)
      @talks = group("Talks", @friday)
      @saturday = group("Saturday", @conference, conference_price: 80)
      @other = group("Waikato")
      settings("conference.root_group_id" => @conference.id.to_s)
      @ann = person("Ann", "Smith")
      @rae = person("Rae", "Jones")
      PageField.create!(page_id: @home.id, name: "registrar_access_reader_ids", content: "999, #{@rae.id}")
    end

    teardown { Payments.gateway = nil }
  end

  def settings(values) = values.each { |key, value| Radiant::Config[key] = value }
  def group(name, parent = nil, **attrs) = RadiantReader::Group.create!(name:, parent_id: parent&.id, **attrs)

  def person(forename, surname, email: "#{forename.downcase}@example.nz", **attrs)
    Reader.create!(forename:, surname:, email:, password: "Pinewood7", password_confirmation: "Pinewood7", activated_at: 1.day.ago,
                   post_line1: "1 Tree Road", post_city: "Rotorua", postcode: "3010", phone: "07 123 4567", **attrs)
  end

  def user(login, **roles)
    User.create!(name: login, login:, email: "#{login}@example.org", password: "password", password_confirmation: "password", **roles)
  end

  def sign_in(reader)
    reset!
    post "/account/reader_session", params: { reader_session: { email: reader.email, password: "Pinewood7" } }
    assert_response :redirect
  end

  def registered(reader, groups: [@friday, @trip], partner: nil, paid: true, method: "cheque", **attrs)
    Registration.create!(reader:, conference_group_id: @conference.id, group_ids: groups.map(&:id), partner_group_ids: Array(partner).map(&:id),
                         single_or_couple: partner ? "couple" : "single", payment_method: method, levy: 160,
                         paid_at: (Time.current if paid), paid_amount: paid ? 160 : 0, **attrs)
  end

  # The form's fields, as a browser posts them.
  def form(groups, options = {}, **fields)
    { conference_subscription: { group_ids: groups.map(&:id), single_or_couple: "single", **fields } }
      .merge(options.to_h { |(day, who), option| ["conference_day_#{day.id}_#{"partner_" if who == :partner}option", option.id] })
  end

  def mine(reader = @ann) = Registration.find_by(reader_id: reader.id)
  def groups_of(reader) = RadiantReader::Membership.where(reader_id: reader.id).pluck(:group_id).sort
  def at(registration, page = nil) = ["/conference_subscriptions/#{registration.id}", page].compact.join("/")
end
