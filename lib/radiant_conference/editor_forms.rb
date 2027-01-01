module RadiantConference
  # What this adds to the page editor's "Add from the site" menu, if the CKEditor
  # extension is installed. The words are in the locale file, under site_forms.
  module EditorForms
    def self.add(editor = defined?(::RadiantCkEditorFilter) && ::RadiantCkEditorFilter)
      return unless editor.respond_to?(:form)

      editor.list("conferences") { Guide.past.map { [_1.id, _1.name] } }
      editor.form "conference", needs: "conference:programme", block: true,
        fields: {
          which: { type: :menu, list: "conferences", blank: true, code: ' id="%{value}"' },
          what: { type: :choice, options: { details: "<r:details />", programme: "<r:programme />", prices: "<r:prices />",
                                            register: "<r:if_open><r:register_link /></r:if_open>" } }
        },
        code: "<r:conference%{which}>%{what}</r:conference>"
    end
  end
end
