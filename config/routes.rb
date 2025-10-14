Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check
  root "reviews#index"
  resources :reviews, only: [:index, :create] do
    collection do
      post :search_suggestions
    end
  end
  resources :movies, only: [:index]
end
