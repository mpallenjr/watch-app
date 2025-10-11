require "test_helper"

class ReviewsControllerTest < ActionDispatch::IntegrationTest
  test "should get new" do
    get reviews_new_url
    assert_response :success
    assert_select "h1", "Permission to Watch?"
    assert_select "form[action=?]", reviews_path
    assert_select "input[name=?]", "prompt"
  end

  test "should create review with valid movie title" do
    # Mock HTTParty response with structured JSON
    mock_response = {
      "choices" => [
        {
          "message" => {
            "content" => {
              "metadata" => {
                "title" => "Speed",
                "year" => 1994,
                "director" => "Jan de Bont"
              },
              "aggregated_review" => {
                "rotten_tomatoes" => { "approval_percentage" => 95 },
                "metacritic" => { "score" => 78 },
                "cinema_score" => "A"
              },
              "review" => {
                "strengths" => ["Great action", "Good pacing"],
                "weaknesses" => ["Some plot holes"]
              },
              "categorical_scores" => {
                "violence" => 7,
                "language" => 4
              },
              "analysis_by_category" => {
                "violence" => "Moderate action violence",
                "language" => "Some strong language"
              }
            }.to_json
          }
        }
      ]
    }

    HTTParty.stub(:post, mock_response) do
      post reviews_path, params: { prompt: "Speed" }
    end

    assert_response :success
    assert_not_nil assigns(:movie_data)
  end

  test "should handle API error response" do
    # Mock HTTParty error response
    mock_response = OpenStruct.new(
      success?: false,
      code: 400,
      "error" => { "message" => "Invalid API key" }
    )

    HTTParty.stub(:post, mock_response) do
      post reviews_path, params: { prompt: "Test movie" }
    end

    assert_response :success
    assert_select ".error-content", "Invalid API key"
  end

  test "should handle AI error response" do
    # Mock AI returning error JSON
    mock_response = {
      "choices" => [
        {
          "message" => {
            "content" => {
              "error" => "not_found",
              "message" => "Could not find information about this title."
            }.to_json
          }
        }
      ]
    }

    HTTParty.stub(:post, mock_response) do
      post reviews_path, params: { prompt: "Nonexistent Movie" }
    end

    assert_response :success
    assert_select ".error-content", "Could not find information about this title."
  end

  test "should show error when no title provided" do
    post reviews_path, params: {}

    assert_response :success
    assert_select ".alert", "Please enter a movie or TV show title."
  end

  test "should handle network error" do
    # Mock HTTParty to raise an exception
    HTTParty.stub(:post) do
      raise StandardError, "Network error"
    end

    post reviews_path, params: { prompt: "Test movie" }

    assert_response :success
    assert_select ".error-content", "Network error"
  end

  test "should handle invalid JSON response" do
    # Mock response with invalid JSON
    mock_response = {
      "choices" => [
        {
          "message" => {
            "content" => "This is not valid JSON"
          }
        }
      ]
    }

    HTTParty.stub(:post, mock_response) do
      post reviews_path, params: { prompt: "Test movie" }
    end

    assert_response :success
    assert_select ".error-content", "Invalid response format from AI. Please try again."
  end
end
