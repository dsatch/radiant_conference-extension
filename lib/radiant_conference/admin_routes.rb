module RadiantConference
  # Readers → Conference, drawn among Radiant's own routes (see the
  # engine), as the reader's admin pages are.
  module AdminRoutes
    def self.draw(map)
      map.scope "admin/readers/conference", module: "radiant_conference/admin", as: "admin_conference" do
        map.get "/", to: "setup#index", as: :setup
        map.post "open", to: "setup#open", as: :open
        map.post "close", to: "setup#close", as: :close
        map.scope ":group_id", controller: "finish", group_id: /\d+/ do
          map.get "finish", action: :show, as: :finish
          map.post "finish", action: :create
          map.get "spreadsheet", action: :spreadsheet, as: :spreadsheet
        end
        map.scope "guide", controller: "guide", as: "guide" do
          map.get "/", action: :continue
          map.post :start, as: :start
          map.post :forget, as: :forget
          map.post :create, as: :create
          map.get "find-pages", action: :pages, as: :pages
          map.get "find-readers", action: :readers, as: :readers
          map.get ":id", action: :show, as: :question
          map.put ":id", action: :update
        end
      end
    end
  end
end
