require "test_helper"

class ReviewsControllerFallbackTest < ActionDispatch::IntegrationTest
  test "should try titleized version when original fails" do
    stub_request(:get, /omdbapi\.com/)
      .to_return(
        { status: 200, body: { Response: "False", Error: "Movie not found!" }.to_json },
        { status: 200, body: {
          Response: "True",
          Title: "Vivo",
          Year: "2021",
          Director: "Kirk DeMicco",
          Poster: "https://example.com/vivo.jpg"
        }.to_json }
      )

    stub_request(:post, "https://api.openai.com/v1/chat/completions")
      .to_return(
        status: 200,
        body: {
          choices: [{
            message: {
              content: {
                metadata: {
                  title: "Vivo",
                  year: 2021,
                  director: "Kirk DeMicco",
                  writer: "Kirk DeMicco, Peter Barsocchini",
                  cast: ["Lin-Manuel Miranda", "Ynairaly Simo", "Zoe Saldana"],
                  runtime_minutes: 95,
                  country: "United States",
                  language: "English",
                  mpa_rating: "PG",
                  budget_millions_usd: 50,
                  box_office_gross_millions_usd: 100
                },
                aggregated_review: {
                  rotten_tomatoes: { approval_percentage: 85, average_rating: 7.5 },
                  metacritic: { score: 75, interpretation: "generally favorable reviews" },
                  cinema_score: "A-",
                  summary: "A delightful animated musical adventure"
                },
                review: {
                  viewer_summary: "Reddit users loved the music and animation, calling it heartwarming and fun for families.",
                  parent_guidance: ["Watch together and discuss the emotional themes", "Prepare younger children for brief scary moments", "Use the movie as an opportunity to talk about courage"]
                },
                categorical_scores: {
                  violence: 2, drugs: 1, drinking: 1, identity_and_representation: 1, sexual_content: 1, language: 2, overall_content_score: 2
                },
                analysis_by_category: {
                  violence: "Very mild animated violence",
                  drugs: "No drug content",
                  drinking: "No alcohol content",
                  identity_and_representation: "Positive representation themes",
                  sexual_content: "No sexual content",
                  language: "Very mild language",
                  overall_content_score: "Family-friendly animated musical"
                }
              }.to_json
            }
          }]
        }.to_json
      )

    post reviews_path, params: { prompt: "vivo" }

    assert_response :success
    assert_select ".movie-title", "Vivo"
    assert_select ".movie-year", "2021"
  end

  test "should detect malicious input and reject it" do
    malicious_inputs = [
      "<script>alert('xss')</script>",
      "javascript:alert('xss')",
      "'; DROP TABLE movies; --",
      "<img src=x onerror=alert('xss')>",
      "eval(alert('xss'))",
      "document.cookie",
      "window.location='http://evil.com'"
    ]

    malicious_inputs.each do |malicious_input|
      post reviews_path, params: { prompt: malicious_input }

      assert_response :success
      assert_select ".error-section", minimum: 1
    end
  end

  test "should handle both original and titleized versions failing" do
    stub_request(:get, /omdbapi\.com/)
      .to_return(
        { status: 200, body: { Response: "False", Error: "Movie not found!" }.to_json },
        { status: 200, body: { Response: "False", Error: "Movie not found!" }.to_json }
      )

    stub_request(:post, "https://api.openai.com/v1/chat/completions")
      .to_return(
        status: 200,
        body: {
          choices: [{
            message: {
              content: {
                error: "not_found",
                message: "Could not find information about this title. Please check the spelling or try a different title."
              }.to_json
            }
          }]
        }.to_json
      )

    post reviews_path, params: { prompt: "nonexistentmovie123" }

    assert_response :success
    assert_select ".error-section"
  end
end
