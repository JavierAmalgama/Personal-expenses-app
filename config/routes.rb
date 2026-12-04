Rails.application.routes.draw do
  mount Rswag::Ui::Engine => '/api-docs'
  mount Rswag::Api::Engine => '/api-docs'
  resource :session, only: [ :create, :destroy ] do
    post :refresh
  end
  resources :users, only: :create
  get :me, to: "users#me"
  patch :me, to: "users#update_me"
  resources :movements do
    resources :reimbursements, only: :create
  end
  resources :categories, only: :index
  resources :events, only: %i[index show create update destroy]

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check
end
