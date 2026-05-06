require "sidekiq/web"

Sidekiq::Web.use ActionDispatch::Cookies
Sidekiq::Web.use ActionDispatch::Session::CookieStore, key: "_github_ingest_session"

Sidekiq::Web.use(Rack::Auth::Basic) do |user, pass|
  ActiveSupport::SecurityUtils.secure_compare(user, ENV.fetch("SIDEKIQ_USER", "admin")) &
    ActiveSupport::SecurityUtils.secure_compare(pass, ENV.fetch("SIDEKIQ_PASSWORD", "admin"))
end

Rails.application.routes.draw do
  get "up"       => "rails/health#show", as: :rails_health_check
  get "/healthz" => "healthz#show"
  get "/metrics" => "metrics#show"

  mount Sidekiq::Web => "/sidekiq"

  resources :events, only: %i[index show], param: :id, constraints: { id: /[^\/]+/ }
end
