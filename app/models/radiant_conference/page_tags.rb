module RadiantConference
  # The conference's Radius tags, so a page about one keeps up with its
  # groups (Dean, 28 December 2026). Included in ::Page by the engine.
  module PageTags
    include ::Radiant::Taggable

    desc %{
      Renders the contained elements for a conference: the current one, or, with an @id@, the one whose group has that id. Give the id on a page about one conference, so it still shows that one when the next is the current one. Renders nothing if there's no such conference.

      Pages can take about five minutes to show a change.

      *Usage:*
      <pre><code><r:conference id="12"><r:name /> <r:programme /></r:conference></code></pre>
    }
    tag "conference" do |tag|
      conference = tag.attr["id"] ? Conference.with_id(tag.attr["id"].to_i) : tag.locals.conference || Conference.current
      if conference
        tag.locals.conference = conference
        tag.expand
      end
    end

    desc %{
      The conference's name.

      *Usage:*
      <pre><code><r:conference:name /></code></pre>
    }
    tag("conference:name") { |tag| ERB::Util.html_escape(conference_programme(tag).name(tag.locals.conference.holder)) }

    desc %{
      The conference's description, from its group.

      *Usage:*
      <pre><code><r:conference:description /></code></pre>
    }
    tag("conference:description") { |tag| conference_programme(tag).description(tag.locals.conference.holder) }

    desc %{
      When and where the conference is, from the @conference_starts@, @conference_ends@ and @conference_venue@ fields of its group's home page. The dates are written like 2027-03-12.

      *Usage:*
      <pre><code><r:conference:details /></code></pre>
    }
    tag("conference:details") { |tag| conference_programme(tag).details }

    desc %{
      The conference's days and events, in order, with their descriptions and what there is to choose from. A day whose group has a published home page links to it.

      *Usage:*
      <pre><code><r:conference:programme /></code></pre>
    }
    tag("conference:programme") { |tag| conference_programme(tag).days }

    desc %{
      A table of what the conference costs: all of it, each day and each choice that costs extra. It has columns for early-bird and non-member prices when the settings use them, and leaves out the days when people can't book them on their own.

      *Usage:*
      <pre><code><r:conference:prices /></code></pre>
    }
    tag("conference:prices") { |tag| conference_programme(tag).prices }

    desc %{
      Renders the contained elements while people can register: it's the current conference, and its registration is open.

      *Usage:*
      <pre><code><r:conference:if_open><r:register_link /></r:conference:if_open></code></pre>
    }
    tag("conference:if_open") { |tag| tag.expand if conference_programme(tag).open? }

    desc %{
      Renders the contained elements while people can't register for the conference.

      *Usage:*
      <pre><code><r:conference:unless_open>Registration isn't open.</r:conference:unless_open></code></pre>
    }
    tag("conference:unless_open") { |tag| tag.expand unless conference_programme(tag).open? }

    desc %{
      A link to the registration form. It says "Register for the conference" unless you give it other words.

      *Usage:*
      <pre><code><r:conference:register_link>Register now</r:conference:register_link></code></pre>
    }
    tag "conference:register_link" do |tag|
      words = tag.double? ? tag.expand : I18n.t("conference_extension.guide.pages.register")
      %(<a href="/conference_subscriptions/new">#{words}</a>)
    end

    desc %{
      Links to the registrar's pages: finding a member to register, every registration, their email addresses, and who's coming to each day and choice. Only the conference's registrars can open them.

      *Usage:*
      <pre><code><r:conference:registrar_links /></code></pre>
    }
    tag("conference:registrar_links") { |tag| conference_programme(tag).registrar_links }

    private

    def conference_programme(tag) = Programme.new(tag.locals.conference)
  end
end
