Rails.application.routes.draw do
  resources :strava_imports, only: %i[new create]

  resource :igpsport_connection, only: %i[edit update destroy] do
    post :sync
  end
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # MCP for Assistants connectés (ADR 0012, docs/mcp.md).
  match "mcp" => "mcp#create", via: %i[post get delete], as: :mcp
  get ".well-known/oauth-protected-resource/mcp" => "mcp/protected_resources#show", as: :mcp_protected_resource

  # The authorization server assistants get their /mcp token from (ADR 0011).
  get ".well-known/oauth-authorization-server" => "oauth/authorization_server_metadata#show", as: :oauth_authorization_server
  get "authorize" => "oauth/authorizations#new", as: :authorize
  post "authorize" => "oauth/authorizations#create"
  post "token" => "oauth/tokens#create", as: :token
  post "revoke" => "oauth/revocations#create", as: :revoke

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Hotwire Native path configuration (fetched by the native apps on launch, pre-login).
  get "configurations/ios_v1"     => "configurations#ios_v1",     as: :ios_configuration
  get "configurations/android_v1" => "configurations#android_v1", as: :android_configuration
  get "configurations/ios_v2"     => "configurations#ios_v2",     as: :ios_v2_configuration
  get "configurations/android_v2" => "configurations#android_v2", as: :android_v2_configuration
  get "configurations/ios_v3"     => "configurations#ios_v3",     as: :ios_v3_configuration
  get "configurations/android_v3" => "configurations#android_v3", as: :android_v3_configuration
  get "configurations/ios_v4"     => "configurations#ios_v4",     as: :ios_v4_configuration
  get "configurations/android_v4" => "configurations#android_v4", as: :android_v4_configuration
  get "configurations/ios_v5"     => "configurations#ios_v5",     as: :ios_v5_configuration
  get "configurations/android_v5" => "configurations#android_v5", as: :android_v5_configuration

  # Browser errors are posted here and reported through Rails.error, so they land
  # wherever server-side errors do.
  mount SolidErrors::Frontend::Engine, at: "/frontend_errors"

  namespace :admin, admin: true do
    resources :users

    # solid_errors is a production-only gem, so the constant doesn't exist in
    # dev/test. Access is gated by `config.solid_errors.base_controller_class`
    # (Admin::AdminController), not by this namespace — a mounted engine doesn't
    # inherit the surrounding scope's filters.
    mount SolidErrors::Engine, at: "solid_errors" if defined?(SolidErrors::Engine)
  end

  resource :map_style, only: %i[ show ]

  resources :users, only: %i[ new create ]
  resource :user, only: %i[ show update destroy ] do
    resources :sessions, only: :destroy, module: :users
    resource :assistant_setup, only: :show, module: :users
  end
  resources :map_privacy_zones, only: %i[ new create edit update destroy ]
  resource :session, only: %i[ show new create destroy ]
  resource :email_verification, only: %i[ show create ]
  resources :passwords, param: :token

  resource :activity_feeds
  resource :notifications, only: :show
  resource :forme, only: :show
  resources :activities do
    resources :segments, only: %i[ new create ]
    resource :streams, only: :show, module: :activities
    resource :planned_route, only: :create, module: :activities
  end
  resources :gears do
    member do
      patch :retire
      patch :reactivate
    end
    resources :components, controller: "gear_components", only: %i[ new create edit update destroy ] do
      post :replace, on: :member
    end
  end
  resources :segments, only: :show
  resources :best_efforts, only: :update
  resources :records, only: :index
  resources :planned_routes, only: %i[ index new create edit update show destroy ] do
    post :preview, on: :collection
    post :import_gpx, on: :collection
    post :copy, on: :member
  end

  resource :heatmap, only: :show do
    get "tiles/:z/:x/:y", action: :tile, as: :tile, format: false,
        constraints: { z: /\d+/, x: /\d+/, y: /\d+/ }
  end

  get "/a/:token", to: "shared/activities#show", as: :shared_activity
  get "/a/:token/preview.png", to: "shared/activities#preview", as: :shared_activity_preview
  get "/r/:token/preview.png", to: "shared/planned_routes#preview", as: :shared_planned_route_preview
  get "/r/:token(.:format)", to: "shared/planned_routes#show",
      as: :shared_planned_route, constraints: { format: /(html|gpx)/ }

  get "privacy", to: "pages#privacy", as: :privacy
  get "support", to: "pages#support", as: :support

  root "activity_feeds#index"

  mount RailsIcons::Engine, at: "/rails_icons" if Rails.env.development?
end
