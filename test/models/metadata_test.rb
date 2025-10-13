require "test_helper"

class MetadataTest < ActiveSupport::TestCase
  test "should create metadata with valid attributes" do
    metadata = Metadata.new(
      title: "Toy Story",
      year: 1995,
      director: "John Lasseter",
      poster_url: "https://example.com/poster.jpg"
    )
    assert metadata.valid?
  end

  test "should require title" do
    metadata = Metadata.new(year: 1995)
    assert_not metadata.valid?
    assert_includes metadata.errors[:title], "can't be blank"
  end

  test "should require year" do
    metadata = Metadata.new(title: "Toy Story")
    assert_not metadata.valid?
    assert_includes metadata.errors[:year], "can't be blank"
  end

  test "should validate year range" do
    metadata = Metadata.new(title: "Test", year: 1800)
    assert_not metadata.valid?

    metadata.year = 2100
    assert_not metadata.valid?

    metadata.year = 1995
    assert metadata.valid?
  end

  test "should normalize title to uppercase" do
    metadata = Metadata.create!(title: "toy story", year: 1995)
    assert_equal "TOY STORY", metadata.title
  end

  test "should display title in proper case" do
    metadata = Metadata.create!(title: "toy story", year: 1995)
    assert_equal "Toy Story", metadata.display_title
  end

  test "find_by_title_and_year should find metadata" do
    Metadata.create!(title: "Toy Story", year: 1995, director: "John Lasseter")

    found = Metadata.find_by_title_and_year("Toy Story", 1995)
    assert_not_nil found
    assert_equal "TOY STORY", found.title
    assert_equal 1995, found.year
  end

  test "find_by_title_and_year should be case insensitive" do
    Metadata.create!(title: "Toy Story", year: 1995)

    found = Metadata.find_by_title_and_year("toy story", 1995)
    assert_not_nil found
    assert_equal "TOY STORY", found.title
  end

  test "find_by_title_and_year should handle mixed case" do
    Metadata.create!(title: "Toy Story", year: 1995)

    found = Metadata.find_by_title_and_year("TOY STORY", 1995)
    assert_not_nil found
    assert_equal "TOY STORY", found.title
  end

  test "find_or_create_with_poster should find existing metadata" do
    existing = Metadata.create!(title: "Toy Story", year: 1995, director: "John Lasseter")

    found = Metadata.find_or_create_with_poster("Toy Story", 1995)
    assert_equal existing.id, found.id
  end

  test "find_or_create_with_poster should create new metadata" do
    assert_difference 'Metadata.count', 1 do
      metadata = Metadata.find_or_create_with_poster("New Movie", 2023, "Director", "poster.jpg")
      assert_equal "NEW MOVIE", metadata.title
      assert_equal 2023, metadata.year
      assert_equal "Director", metadata.director
      assert_equal "poster.jpg", metadata.poster_url
    end
  end

  test "should prevent duplicate entries with different case" do
    Metadata.create!(title: "Toy Story", year: 1995)

    assert_no_difference 'Metadata.count' do
      Metadata.find_or_create_with_poster("toy story", 1995)
    end

    assert_equal 1, Metadata.where(year: 1995).count
  end

  test "should have many reviews" do
    metadata = Metadata.create!(title: "Toy Story", year: 1995)
    review = Review.create!(
      metadata: metadata,
      metadata_json: '{"title": "Toy Story"}',
      aggregated_review_json: '{}',
      review_json: '{}',
      categorical_scores_json: '{}',
      analysis_by_category_json: '{}'
    )

    assert_includes metadata.reviews, review
  end
end
