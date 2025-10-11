class MoviesController < ApplicationController
  def index
    @movies = Movie.order(:title, :year)
  end
end
