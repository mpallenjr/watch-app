Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check
  root "reviews#new"
  get "reviews", to: redirect("reviews/new")
  resources :reviews, only: [:new, :create]
  resources :movies, only: [:index]
end
