# frozen_string_literal: true

Rails.application.routes.draw do
  devise_for :users, path: "people/users",
    path_names: {sign_in: "sign-in", sign_out: "sign-out"},
    controllers: {
      sessions: "people/users/sessions",
      omniauth_callbacks: "people/users/omniauth_callbacks",
      passwords: "people/users/passwords",
      confirmations: "people/users/confirmations"
    }
  get "people/users/signed-out", to: "landing#signed_out", as: :user_signed_out

  # The public signup form for new communities. Reviewing signups is under /admin.
  namespace :communities do
    resources :signups, only: %i[new create] do
      get :submitted, on: :collection
    end
  end

  # Stripe webhook endpoint. Lives on the apex domain (Stripe posts to a fixed URL) and is
  # authenticated by signature verification, not by session. See Stripe::WebhooksController.
  namespace :stripe do
    post "webhooks", to: "webhooks#create"
  end

  # Telnyx's 10DLC status webhooks, on the apex domain like Stripe's. See Telnyx::WebhooksController.
  namespace :telnyx do
    post "webhooks", to: "webhooks#create"
  end

  resources :domains, only: %i[index show new create destroy]

  namespace :people do
    resources :sign_in_invitations, path: "sign-in-invitations", only: %i[new create]
    resources :birthdays, only: :index
    resources :vehicles, only: :index
    resources :member_types, path: "member-types"
    resource :settings, only: %i[edit update]
    resources :memorials do
      resources :messages, only: %i[edit create update destroy], controller: "memorial_messages"
    end
    resource :password_change, only: %i[show edit update], path: "password-change" do
      patch :check
      post :strength
    end
  end

  scope module: :notifications do
    resource :preferences, path: "notifications", only: %i[show update], as: :notification_preferences
    # Public, signed List-Unsubscribe URL from notification emails. POST is RFC 8058 one-click unsubscribe.
    get "notifications/unsubscribe/:token", to: "unsubscribes#show", as: :notification_unsubscribe
    post "notifications/unsubscribe/:token", to: "unsubscribes#create"
  end

  resources :users do
    collection do
      patch :update_setting, path: "update-setting"
    end
    member do
      put :activate
      put :deactivate
      put :resend_email_confirmation
      delete :cancel_email_change
      delete :clear_google_id, path: "clear-google-id"
      post :impersonate
      post :unimpersonate
    end
  end

  namespace :meals do
    resource :settings, only: %i[edit update]
    resource :restrictions, only: %i[edit update]
    resources :signups, only: %i[create update]
    resources :assignments, only: %i[update destroy]
    resources :formulas do
      member do
        put :activate
        put :deactivate
      end
    end
    resources :imports, only: %i[show new create]
    resources :roles, except: :show do
      member do
        put :activate
        put :deactivate
      end
    end
    resources :types, except: :show do
      collection do
        get :categories
      end
      member do
        put :activate
        put :deactivate
      end
    end
  end

  get "/meals/reports", to: redirect("/meals/report") # Legacy path
  # The signups export used to live here, sharing its URL with the signup form's AJAX POST. Some phones
  # later reload a page at the POST's URL, which sent members to the export and a 403.
  get "/meals/signups", to: redirect("/meals", status: 302)

  resources :meals, controller: "meals/meals" do
    collection do
      get :jobs
      get :report
      get :export_signups, path: "export-signups"
      get :worker_form, path: "worker-form"
      get :reimbursee_paypal_email, path: "reimbursee-paypal-email"
    end
    member do
      put :close
      put :reopen
      get :summary
      put :unfinalize
    end

    resources :messages, only: %i[new create], module: :meals
    resource :finalize, only: %i[new create], module: :meals, controller: :finalize do
      member do
        get :complete
      end
    end
  end

  resources :meals, controller: "meals/meals_household_worker_change", path: "meals/worker-form",
    as: "meal_worker_form", only: :update

  # These routes are provided because Rails guesses meals_meal_path and meals_meals_path even
  # though we prefer meals_path (above) in code we write. Both this route and
  # the above one will lead to the same controller and URL.
  namespace :meals, path: "" do
    resources :meals
  end

  # `namespace :x` is just a shorthand for scope :x, module: :x, as: :x
  # scope :x adds /x/ as a URL prefix
  # scope module: :x adds /x as a controller prefix (controllers will be fetched under controllers/x/foo.rb)
  # scope as: :x adds the x as a prefix for path helpers
  # We just want controller and path helper prefixes
  scope as: :groups, module: :groups do
    resources :groups do
      member do
        put :activate
        put :deactivate
        put :join
        put :leave
      end
    end
  end

  namespace :groups do
    namespace :mailman do
      get "templates/:template_name/:list_id/:locale",
        to: "templates#show", constraints: {list_id: /.*/}, defaults: {format: "text"}

      resources :lists, only: [] do
        member do
          post :sync
          put :opt_out
          put :opt_in
        end
      end
    end
  end

  namespace :calendars do
    resources :events do
      # Re-renders the parts of the event form that depend on its other fields. See
      # EventsController#form_refresh.
      post :form_refresh, on: :collection
      post :form_refresh, on: :member
    end
    resources :eventlets, only: %i[show update destroy] do
      # Which scope choices a drag of this eventlet may offer. See EventletsController#move_choices.
      get :move_choices, on: :member
    end
    resources :protocols
    resources :groups, only: %i[new edit create update destroy]

    # These URLs should always have a 20 character token with alphanumeric chars plus - and _.
    # Enforcing this will make it easier to distinguish from other calendars routes in future.
    calendar_token_constraints = {token: /[A-Za-z0-9_-]{20}/}.freeze

    # Gen 1 legacy calendar export routes. They are highly constrained.
    # These come first so they don't get gobbled up by more generic calendar routes below.
    get ":type/:token",
      to: "legacy_exports#personalized",
      as: nil,
      constraints: calendar_token_constraints.merge(
        # These are the original calendar export types. Only these need to work for legacy URLs.
        type: /meals|community-meals|all-meals|shifts|reservations|your-reservations/
      )

    # Gen 2 legacy calendar export routes. These are resource-style because they assumed one calendar
    # per export.
    # This is the old export page that now shows a notice directing folks to the new one.
    get "exports/old", to: "legacy_exports#index", as: :legacy_exports
    put "exports/hide_legacy_links", to: "legacy_exports#hide_legacy_links", as: :hide_legacy_export_links

    # This is the personalized show action, allowing paths to include the user's calendar token,
    # e.g. /calendars/exports/meals/D7sbPv7YCUhxMs4Pyx9D.
    # The "your-*" types predate the "My" naming. Existing subscriptions use them, so they stay.
    # The calendar's type gets captured as the :id param, so this is equivalent to
    # /calendars/exports/:type/:token
    get "exports/:type/:token",
      to: "legacy_exports#personalized",
      as: :personalized_exports,
      constraints: calendar_token_constraints.merge(
        type: /meals|your-meals|community-meals|all-meals|your-jobs|community-events|your-events/
      )

    # This is the community show action, allowing paths to include the community's calendar token.
    # The community part is indicated by a leading +, e.g.
    # e.g. /calendars/exports/meals/+X7sbPv7YCUhxMs4Pyx9D.
    get "exports/:type/+:token",
      to: "legacy_exports#nonpersonalized",
      as: :nonpersonalized_exports,
      constraints: calendar_token_constraints.merge(
        type: /community-meals|all-meals|community-events/
      )

    # Gen 3 (current) calendar export routes
    get "exports", to: "exports#index", constraints: {format: :html}
    get "community-export", to: "exports#nonpersonalized", constraints: {format: :ics}
    get "export", to: "exports#personalized", constraints: {format: :ics}
    put "exports/reset_token", to: "exports#reset_token"
  end

  resources :calendars, except: :show, controller: "calendars/calendars" do
    member do
      put :activate
      put :deactivate
      put :move
    end

    resources :events, controller: "calendars/events"
  end

  # These routes are provided because Rails guesses calendars_calendar_path and calendars_calendars_path even
  # though we prefer calendars_path (above) in code we write. Both these routes and
  # the above ones will lead to the same controller and URL.
  namespace :calendars, path: "" do
    resources :calendars do
      member do
        put :activate
        put :deactivate
        put :move
      end
    end
  end

  resources :households do
    member do
      put :activate
      put :deactivate
    end
  end

  resources :roles, only: :index

  resources :accounts, only: %i[index show edit update] do
    collection do
      get :mine
      get :yours, to: redirect(path: "/accounts/mine") # Legacy path, linked from old statement emails
      put :apply_late_fees
    end
    resources :transactions, only: %i[index new create]
  end

  resources :transactions, only: :index

  resources :statements, only: [:show] do
    collection do
      post :generate
      get :more
    end
  end

  namespace :billing do
    resources :templates, except: [:show] do
      collection do
        post :apply
        post :review
      end
    end
    resources :transaction_types, except: :show, path: "transaction-types" do
      member do
        put :activate
        put :deactivate
      end
    end
  end

  # Top-level search.
  get "search", to: "search#index", as: :search

  resources :wiki_pages, controller: "wiki/pages", param: :slug, path: "wiki" do
    collection do
      get :all
    end
    member do
      get :history
      get :compare
    end
  end

  namespace :messaging do
    resource :settings, only: :show
    resource :setup, only: %i[new create]
  end

  # The public texting program page, linked from the community's 10DLC registration.
  get "/texting", to: "messaging/programs#show", as: :texting_program

  namespace :gdrive do
    get "/", to: "browse#index", as: :home
    get "item/:item_id", to: "browse#index", as: :browse

    get "/config", to: "config#index", as: :config
    get "/config/guide", to: "config#guide", as: :guide
    post "/config", to: "config#update"
    patch "/config", to: "config#update"

    resources :items, only: %i[new create destroy]
    resources :item_groups, path: "item-groups", only: %i[new create destroy]

    namespace :setup do
      get "auth/callback", to: "auth#callback", as: :auth_callback
      delete "auth/revoke", to: "auth#revoke", as: :auth_revoke
    end

    namespace :migration do
      resources :operations, only: %i[new edit create update destroy] do
        member do
          post "rescan"
        end
      end

      namespace :dashboard do
        get "/", to: redirect("/gdrive/migration/dashboard/status"), as: :home
        get "status", to: "status#show", as: :status

        # This is Devise.email_regexp without the anchor characters.
        resources :owners, only: %i[index show], id: /\S+@\S+\.\S+/, format: :html do
          collection do
            post :send_requests
          end
        end

        resources :files, only: %i[index]
        resources :logs, only: %i[index]
      end
      get "request/callback", to: "request#callback", as: :request_callback
      get "request/:token", to: "request#intro", as: :request
      get "request/:token/step1", to: "request#step1", as: :request_step1
      get "request/:token/step2", to: "request#step2", as: :request_step2
      get "request/:token/step3", to: "request#step3", as: :request_step3
      get "request/:token/step4", to: "request#step4", as: :request_step4
      get "request/:token/step5", to: "request#step5", as: :request_step5
      get "request/:token/finish", to: "request#finish", as: :request_finish
      get "request/:token/opt-out", to: "request#opt_out", as: :request_opt_out
      patch "request/:token/confirm-opt-out", to: "request#confirm_opt_out", as: :request_confirm_opt_out
      patch "request/:token/un-opt-out", to: "request#un_opt_out", as: :request_un_opt_out

      post "changes", to: "webhooks#changes", as: :changes_webhook
    end
  end

  namespace :work do
    # Period management (not period-scoped). Period slugs are the :id.
    resources :periods do
      member do
        get :review_notices
        post :send_notices
      end
    end
    resource :settings, only: %i[edit update]

    # Landing pages (no period selected) — show a period picker or redirect to the sole period.
    get "signups", to: "shifts#index", as: :shifts
    get "jobs", to: "jobs#index", as: :jobs
    get "report", to: "periods#report", as: :report

    # Period-scoped content pages. The :period_id segment is a period slug.
    scope ":period_id", as: :period do
      resources :shifts, path: :signups, only: %i[index show] do
        member do
          post :signup
          delete :unsignup
        end
      end
      resources :jobs
      get "report", to: "periods#report", as: :report
    end

    get "/", to: redirect("/work/signups")
  end

  resources :uploads, only: :create

  # Community settings, for community admins.
  scope module: :app_settings do
    resource :settings, only: %i[edit update]

    # The community's single sign-on secret, linked from the community settings page.
    resource :sso_secret, path: "settings/sso", only: :show do
      put :reset
    end
  end

  namespace :admin do
    # Operator pages (apex domain; span all clusters). /admin redirects to the first one the user can see.
    get "/", to: "home#show", as: :home

    resources :communities, only: %i[index show destroy] do
      post :resync_all, path: "resync-all", on: :collection
      put :activate, on: :member
    end

    # Announcements to every admin, by email and on the support forum.
    resources :announcements, only: %i[index show new edit create update] do
      member do
        get :preview
        post :deliver
      end
    end

    # Reviewing signups for new communities. The public form is Communities::SignupsController.
    resources :signups, only: :index do
      member do
        get :review
        post :act
        post :retry
      end
    end

    # Legacy: community settings were here until they moved to /settings/edit (they're for community
    # admins, not operators). :type was always "community". Kept so old links and bookmarks still work.
    get "settings/:type", to: redirect("/settings/edit", status: 301), as: :legacy_settings

    # Operator dashboard for domains (apex domain; spans all clusters).
    resources :domains, only: %i[index show] do
      post :refresh, on: :collection
      post :refresh, on: :member
    end

    # Operator dashboard for feature flags (apex domain; flags are global, users from any cluster).
    resources :feature_flags, path: "feature-flags" do
      get :user_search, path: "user-search", on: :collection, defaults: {format: :json}
    end
  end

  namespace :subscription do
    get "/", to: "subscriptions#show"
    post "/start-payment", to: "subscriptions#start_payment", as: :start_payment
    get "/payment", to: "subscriptions#payment", as: :payment
    get "/success", to: "subscriptions#success", as: :success
    post "/messaging-topup/preview", to: "messaging_topups#preview", as: :messaging_topup_preview
    patch "/messaging-topup", to: "messaging_topups#update", as: :messaging_topup
    delete "/messaging-topup", to: "messaging_topups#destroy"
  end

  get "sso", to: "single_sign_on#sign_on"

  get "ping", to: "landing#ping"
  get "inactive", to: "home#inactive"
  get "about/:page", to: "landing#public_static"

  authenticated :user do
    root to: "home#index", as: :authenticated_root
  end

  root to: "landing#index"
end
