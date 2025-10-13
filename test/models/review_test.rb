require "test_helper"

class ReviewTest < ActiveSupport::TestCase
  def setup
    @metadata = Metadata.create!(title: "Toy Story", year: 1995, director: "John Lasseter")
    @api_response = {
      'metadata' => {
        'title' => 'Toy Story',
        'year' => 1995,
        'director' => 'John Lasseter'
      },
      'aggregated_review' => {
        'rotten_tomatoes' => { 'approval_percentage' => 100 }
      },
      'review' => {
        'viewer_summary' => 'Great movie'
      },
      'categorical_scores' => {
        'violence' => 1
      },
      'analysis_by_category' => {
        'violence' => 'No violence'
      }
    }
  end

  test "should create review with valid attributes" do
    review = Review.new(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )
    assert review.valid?
  end

  test "should require metadata" do
    review = Review.new(
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )
    assert_not review.valid?
  end

  test "should require metadata_json" do
    review = Review.new(
      metadata: @metadata,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )
    assert_not review.valid?
    assert_includes review.errors[:metadata_json], "can't be blank"
  end

  test "should require aggregated_review_json" do
    review = Review.new(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )
    assert_not review.valid?
    assert_includes review.errors[:aggregated_review_json], "can't be blank"
  end

  test "should require review_json" do
    review = Review.new(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )
    assert_not review.valid?
    assert_includes review.errors[:review_json], "can't be blank"
  end

  test "should require categorical_scores_json" do
    review = Review.new(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )
    assert_not review.valid?
    assert_includes review.errors[:categorical_scores_json], "can't be blank"
  end

  test "should require analysis_by_category_json" do
    review = Review.new(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json
    )
    assert_not review.valid?
    assert_includes review.errors[:analysis_by_category_json], "can't be blank"
  end

  test "should parse metadata_data correctly" do
    review = Review.create!(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )

    assert_equal 'Toy Story', review.metadata_data['title']
    assert_equal 1995, review.metadata_data['year']
    assert_equal 'John Lasseter', review.metadata_data['director']
  end

  test "should parse aggregated_review_data correctly" do
    review = Review.create!(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )

    assert_equal 100, review.aggregated_review_data['rotten_tomatoes']['approval_percentage']
  end

  test "should parse review_data correctly" do
    review = Review.create!(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )

    assert_equal 'Great movie', review.review_data['viewer_summary']
  end

  test "should parse categorical_scores_data correctly" do
    review = Review.create!(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )

    assert_equal 1, review.categorical_scores_data['violence']
  end

  test "should parse analysis_by_category_data correctly" do
    review = Review.create!(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )

    assert_equal 'No violence', review.analysis_by_category_data['violence']
  end

  test "should return complete_review_data structure" do
    review = Review.create!(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json,
      poster_url: "https://example.com/poster.jpg"
    )

    complete_data = review.complete_review_data

    assert_equal 'Toy Story', complete_data[:metadata]['title']
    assert_equal 100, complete_data[:aggregated_review]['rotten_tomatoes']['approval_percentage']
    assert_equal 'Great movie', complete_data[:review]['viewer_summary']
    assert_equal 1, complete_data[:categorical_scores]['violence']
    assert_equal 'No violence', complete_data[:analysis_by_category]['violence']
    assert_equal "https://example.com/poster.jpg", complete_data[:poster_url]
  end

  test "find_by_metadata should find review" do
    review = Review.create!(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )

    found = Review.find_by_metadata(@metadata)
    assert_equal review.id, found.id
  end

  test "create_from_api_response should create review" do
    assert_difference 'Review.count', 1 do
      review = Review.create_from_api_response(@metadata, @api_response, "https://example.com/poster.jpg")

      assert_equal @metadata, review.metadata
      assert_equal 'Toy Story', review.metadata_data['title']
      assert_equal 1995, review.metadata_data['year']
      assert_equal "https://example.com/poster.jpg", review.poster_url
    end
  end

  test "should belong to metadata" do
    review = Review.create!(
      metadata: @metadata,
      metadata_json: @api_response['metadata'].to_json,
      aggregated_review_json: @api_response['aggregated_review'].to_json,
      review_json: @api_response['review'].to_json,
      categorical_scores_json: @api_response['categorical_scores'].to_json,
      analysis_by_category_json: @api_response['analysis_by_category'].to_json
    )

    assert_equal @metadata, review.metadata
  end
end
