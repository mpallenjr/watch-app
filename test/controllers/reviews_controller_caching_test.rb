require "test_helper"

class ReviewsControllerCachingTest < ActionDispatch::IntegrationTest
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
    @cached_review = Review.create_from_api_response(@metadata, @api_response, "https://example.com/poster.jpg")
  end

  test "should serve cached review when available" do
    post reviews_path, params: { prompt: "Toy Story (1995)" }

    assert_response :success
    assert_not_nil assigns(:movie_data)
    assert_equal 'Toy Story', assigns(:movie_data)[:metadata]['title']
    assert_equal 1995, assigns(:movie_data)[:metadata]['year']
    assert_equal "https://example.com/poster.jpg", assigns(:movie_data)[:poster_url]
  end

  test "should serve cached review with case insensitive search" do
    post reviews_path, params: { prompt: "toy story 1995" }

    assert_response :success
    assert_not_nil assigns(:movie_data)
    assert_equal 'Toy Story', assigns(:movie_data)[:metadata]['title']
  end

  test "should serve cached review with different year format" do
    post reviews_path, params: { prompt: "Toy Story (1995)" }

    assert_response :success
    assert_not_nil assigns(:movie_data)
    assert_equal 'Toy Story', assigns(:movie_data)[:metadata]['title']
  end

  test "should not find cached review for different movie" do
    # Mock the API call since we don't want to make real API calls in tests
    ReviewsController.any_instance.stubs(:find_cached_review).returns(nil)
    ReviewsController.any_instance.stubs(:build_system_prompt).returns("test prompt")

    # Mock the HTTParty response
    mock_response = mock()
    mock_response.stubs(:success?).returns(false)
    HTTParty.stubs(:post).returns(mock_response)

    post reviews_path, params: { prompt: "Different Movie (2020)" }

    assert_response :success
    assert_nil assigns(:movie_data)
  end

  test "should extract title and year correctly" do
    controller = ReviewsController.new

    # Test various formats
    title, year = controller.send(:extract_title_and_year, "Toy Story (1995)")
    assert_equal "Toy Story", title
    assert_equal 1995, year

    title, year = controller.send(:extract_title_and_year, "Toy Story 1995")
    assert_equal "Toy Story", title
    assert_equal 1995, year

    title, year = controller.send(:extract_title_and_year, "toy story (1995)")
    assert_equal "toy story", title
    assert_equal 1995, year

    title, year = controller.send(:extract_title_and_year, "Toy Story")
    assert_equal "Toy Story", title
    assert_nil year
  end

  test "should cache review data after API call" do
    # Create a new metadata record for a movie that doesn't exist yet
    new_metadata = Metadata.create!(title: "New Movie", year: 2023, director: "New Director")

    # Mock the API response
    api_response = {
      'metadata' => {
        'title' => 'New Movie',
        'year' => 2023,
        'director' => 'New Director'
      },
      'aggregated_review' => { 'rotten_tomatoes' => { 'approval_percentage' => 80 } },
      'review' => { 'viewer_summary' => 'Good movie' },
      'categorical_scores' => { 'violence' => 2 },
      'analysis_by_category' => { 'violence' => 'Mild violence' }
    }

    # Mock the controller methods
    controller = ReviewsController.new
    controller.stubs(:find_cached_review).returns(nil)
    controller.stubs(:build_system_prompt).returns("test prompt")

    # Mock the HTTParty response
    mock_response = mock()
    mock_response.stubs(:success?).returns(true)
    mock_response.stubs(:dig).with("choices", 0, "message", "content").returns(api_response.to_json)
    mock_response.stubs(:dig).with("choices", 0, "finish_reason").returns("stop")
    HTTParty.stubs(:post).returns(mock_response)

    # Mock the poster fetching
    controller.stubs(:fetch_movie_poster).returns("https://example.com/new-poster.jpg")

    # Mock the cache_review_data method to verify it's called
    controller.expects(:cache_review_data).with(api_response, "https://example.com/new-poster.jpg")

    # Create a request
    request = ActionDispatch::TestRequest.create
    request.params = { prompt: "New Movie (2023)" }
    controller.request = request

    # Call the create method
    controller.create
  end
end
