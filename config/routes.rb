Rails.application.routes.draw do
  mount Rswag::Ui::Engine => '/api-docs'
  mount Rswag::Api::Engine => '/api-docs'
  # No auth: the dev server is bound to 0.0.0.0, so it only answers requests from this machine.
  if Rails.env.development?
    require "sidekiq/web"
    require "sidekiq/cron/web"
    constraints(->(request) { request.local? }) { mount Sidekiq::Web => "/sidekiq" }
  end
  resource :session, only: [ :create, :destroy ] do
    post :refresh
    post :google
  end
  # GET /auth/google_oauth2 is answered by the OmniAuth middleware before reaching the router.
  get "auth/:provider/callback", to: "oauth#callback", as: :oauth_callback
  get "auth/failure", to: "oauth#failure", as: :oauth_failure
  resources :users, only: :create
  get :me, to: "users#me"
  patch :me, to: "users#update_me"
  resources :movements do
    resources :reimbursements, only: :create
  end
  resources :categories, only: :index
  resources :monthly_stats, only: :index
  resources :category_totals, only: :index
  resources :events, only: %i[index show create update destroy]

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check
end
