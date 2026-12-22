# The conference's pages, at the old addresses.
RadiantConference::Engine.routes.draw do
  resources :conference_subscriptions, controller: "registrations", except: :show do
    collection do
      match :invite, via: %i[get post]
      get :email
      # The payment provider's background notice, in case the member never
      # comes back.
      match :payment_notification, via: %i[get post]
    end
    member do
      get :pay_online
      get :payment_finished
      get :receipt
    end
  end

  # The branch admin pages of the conference's own groups. Any other
  # group's go on to the membership manager.
  scope "branch_admin/:group_id", constraints: { group_id: /\d+/ } do
    constraints ->(request) { RadiantConference::Conference.current&.group(request.path_parameters[:group_id]) } do
      get "/", to: "groups#index", as: :conference_group
      get "email", to: "groups#email", as: :conference_group_email
      get "edit/:membership_id", to: "groups#edit", as: :edit_conference_member
    end
  end
end
