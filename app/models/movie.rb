class Movie < ApplicationRecord
  validates :title, presence: true
  validates :year, presence: true, numericality: { greater_than: 1800, less_than: 2100 }

  # Normalize title before saving
  before_save :normalize_title

  # Find movie by title and year (case insensitive)
  def self.find_by_title_and_year(title, year)
    normalized_title = normalize_title_string(title)
    where("title = ? AND year = ?", normalized_title, year).first
  end

  # Create or find movie with poster URL
  def self.find_or_create_with_poster(title, year, director = nil, poster_url = nil)
    normalized_title = normalize_title_string(title)
    movie = find_by_title_and_year(title, year)

    if movie
      # Update poster_url if we have a new one and the old one is nil
      if poster_url.present? && movie.poster_url.blank?
        movie.update(poster_url: poster_url)
      end
      # Update director if we have a new one and the old one is nil
      if director.present? && movie.director.blank?
        movie.update(director: director)
      end
      movie
    else
      create(
        title: normalized_title,
        year: year,
        director: director,
        poster_url: poster_url
      )
    end
  end

  # Display title in proper case for UI
  def display_title
    title.titleize
  end

  private

  def normalize_title
    self.title = self.class.normalize_title_string(self.title)
  end

  def self.normalize_title_string(title)
    return nil if title.blank?
    title.strip.upcase
  end
end
