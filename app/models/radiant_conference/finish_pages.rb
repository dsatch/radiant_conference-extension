module RadiantConference
  # A conference's pages, for when it's finished (Finish): its home page and
  # those below it, its groups' home pages, and any that only its groups
  # keep private. The site's own home page is never one of them.
  class FinishPages
    def initialize(conference) = @conference = conference

    def list = @list ||= with_below([home, *others].compact.uniq).sort_by(&:path)

    # Whether the guided setup made it, as far as can be told: the pages for
    # the conference and its registrars have its tags for this conference,
    # and a day's page is right below the first, for the day's group.
    def made?(page)
      return true if page.parts.any? { _1.content.to_s.match?(/<r:conference id=["']#{@conference.id}["']/) }

      home && page.parent_id == home.id && days.any? { _1.homepage_id == page.id && page.group_ids == [_1.id] }
    end

    # Ticked to begin with: those the guided setup made, unless there's a
    # page below that it didn't.
    def ticked = @ticked ||= list.select { |page| [page, *below(page)].all? { made?(_1) } }.map(&:id)

    # Every page below one of them.
    def below(page) = list.select { ancestors(_1).include?(page.id) }

    private

    def home
      page = @conference.homepage
      page unless page&.parent_id.nil?
    end

    def days = @conference.groups.reject { _1.id == @conference.id }

    def others
      ids = days.filter_map(&:homepage_id)
      ::Page.where(id: ids).to_a.concat(RadiantReader::GroupRemoval.new(@conference.holder).pages).reject { _1.parent_id.nil? }
    end

    def with_below(pages)
      level = pages
      while level.any?
        level = ::Page.where(parent_id: level.map(&:id)).where.not(id: pages.map(&:id)).to_a
        pages += level
      end
      pages
    end

    def ancestors(page)
      parents = list.to_h { [_1.id, _1.parent_id] }
      ids = []
      id = page.parent_id
      while id && !ids.include?(id)
        ids << id
        id = parents[id]
      end
      ids
    end
  end
end
