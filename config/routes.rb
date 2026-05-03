Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  resources :events, only: %i[index show], param: :id, constraints: { id: /[^\/]+/ }
end
