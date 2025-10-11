require "test_helper"

class MovieTest < ActiveSupport::TestCase
  test "should create movie with valid attributes" do
    movie = Movie.new(
      title: "Toy Story",
      year: 1995,
      director: "John Lasseter",
      poster_url: "https://example.com/poster.jpg"
    )
    assert movie.valid?
  end

  test "should require title" do
    movie = Movie.new(year: 1995)
    assert_not movie.valid?
    assert_includes movie.errors[:title], "can't be blank"
  end

  test "should require year" do
    movie = Movie.new(title: "Toy Story")
    assert_not movie.valid?
    assert_includes movie.errors[:year], "can't be blank"
  end

  test "should validate year range" do
    movie = Movie.new(title: "Test", year: 1800)
    assert_not movie.valid?

    movie.year = 2100
    assert_not movie.valid?

    movie.year = 1995
    assert movie.valid?
  end

  test "should normalize title to uppercase" do
    movie = Movie.create!(title: "toy story", year: 1995)
    assert_equal "TOY STORY", movie.title
  end

  test "should display title in proper case" do
    movie = Movie.create!(title: "toy story", year: 1995)
    assert_equal "Toy Story", movie.display_title
  end

  test "find_by_title_and_year should find movie" do
    Movie.create!(title: "Toy Story", year: 1995, director: "John Lasseter")

    found = Movie.find_by_title_and_year("Toy Story", 1995)
    assert_not_nil found
    assert_equal "TOY STORY", found.title
    assert_equal 1995, found.year
  end

  test "find_by_title_and_year should be case insensitive" do
    Movie.create!(title: "Toy Story", year: 1995)

    found = Movie.find_by_title_and_year("toy story", 1995)
    assert_not_nil found
    assert_equal "TOY STORY", found.title
  end

  test "find_by_title_and_year should handle mixed case" do
    Movie.create!(title: "Toy Story", year: 1995)

    found = Movie.find_by_title_and_year("TOY STORY", 1995)
    assert_not_nil found
    assert_equal "TOY STORY", found.title
  end

  test "find_or_create_with_poster should find existing movie" do
    existing = Movie.create!(title: "Toy Story", year: 1995, director: "John Lasseter")

    found = Movie.find_or_create_with_poster("Toy Story", 1995)
    assert_equal existing.id, found.id
  end

  test "find_or_create_with_poster should create new movie" do
    assert_difference 'Movie.count', 1 do
      movie = Movie.find_or_create_with_poster("New Movie", 2023, "Director", "poster.jpg")
      assert_equal "NEW MOVIE", movie.title
      assert_equal 2023, movie.year
      assert_equal "Director", movie.director
      assert_equal "poster.jpg", movie.poster_url
    end
  end

  test "should prevent duplicate entries with different case" do
    Movie.create!(title: "Toy Story", year: 1995)

    assert_no_difference 'Movie.count' do
      Movie.find_or_create_with_poster("toy story", 1995)
    end

    assert_equal 1, Movie.where(year: 1995).count
  end
