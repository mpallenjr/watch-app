class MoviesController < ApplicationController
  def index
    @movies = Metadata.order(:title, :year)
  end
end
