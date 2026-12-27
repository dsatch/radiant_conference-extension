module RadiantConference
  # A conference: its top reader group, chosen in the
  # conference.root_group_id setting, and the days and options below it.
  class Conference
    # Finds groups for the levy rules, which ask as ActiveRecord does. Each
    # has the price at the rate they pay (Rate).
    Finder = Struct.new(:conference, :rate) do
      def conference_groups_holder = find(conference.id)

      def find(ids)
        return ids.map { find(_1) } if ids.is_a?(Array)

        group = conference.group(ids) || raise(ActiveRecord::RecordNotFound, "no conference group #{ids}")
        price = rate.price(group)
        group.dup.tap do |found|
          found.id = group.id
          found.define_singleton_method(:is_conference_group?) { true }
          found.define_singleton_method(:conference_price) { price }
        end
      end
    end

    attr_reader :holder

    def self.current = with_id(Settings[Settings::ROOT])

    def self.with_id(id)
      holder = id.presence && RadiantReader::Group.find_by(id:)
      holder && new(holder)
    end

    def initialize(holder) = @holder = holder

    delegate :id, :name, to: :holder

    # The conference group and everything below it, in order.
    def groups = @groups ||= holder.subtree.to_a
    def group(id) = groups.find { _1.id == id.to_i }
    def children(group) = groups.select { RegistrationStatus.parent_id(_1) == group.id }
    def finder(rate = Rate.ordinary) = Finder.new(self, rate)
    def homepage = holder.homepage

    # The readers listed in the home page's registrar_access_reader_ids.
    def registrar?(reader)
      !reader.nil? && RegistrationFlow.registrar?(reader.id, homepage&.field("registrar_access_reader_ids")&.content)
    end

    # Where a secretary who is a registrar goes on to; nil otherwise.
    def invite_path(reader) = RegistrarPages.invite_path(holder, reader_id: reader.id)

    def registration_for(reader)
      Registration.where(reader_id: reader.id, conference_group_id: id).order(:id).first&.tap { _1.conference = self }
    end

    def new_registration(reader) = Registration.new(reader:, conference_group_id: id).tap { _1.conference = self }

    # Everyone with a registration, one each, for the registrar's pages.
    def registrants
      @registrants ||= registrants_for(Registration.where(conference_group_id: id).order(:id).includes(:reader))
    end

    # Found readers, each with their registration if they have one.
    def registrants_among(readers)
      have = registrants_for(Registration.where(conference_group_id: id, reader_id: readers.map(&:id)).order(:id)).index_by(&:id)
      readers.map { |reader| have[reader.id] || Registrant.new(reader, nil) }
    end

    private

    # A deleted reader's registration stays in the database, unlisted.
    def registrants_for(registrations)
      registrations.select(&:reader).uniq(&:reader_id).map do |registration|
        registration.conference = self
        Registrant.new(registration.reader, registration)
      end
    end
  end
end
