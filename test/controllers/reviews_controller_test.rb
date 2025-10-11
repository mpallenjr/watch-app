require "test_helper"

class ReviewsControllerTest < ActionDispatch::IntegrationTest
  test "should get new" do
    get reviews_new_url
    assert_response :success
    assert_select "h1", "Permission to Watch?"
    assert_select "form[action=?]", reviews_path
    assert_select "textarea[name=?]", "prompt"
    assert_select "input[type=file][name=?]", "image"
  end

  test "should create review with text only" do
    # Mock HTTParty response
    mock_response = {
      "output_text" => "This is a test response"
    }

    HTTParty.stub(:post, mock_response) do
      post reviews_path, params: { prompt: "Test prompt" }
    end

    assert_response :success
    assert_select ".response-content", "This is a test response"
  end

  test "should create review with image only" do
    # Create a test image file
    test_image = fixture_file_upload("test_image.jpg", "image/jpeg")

    # Mock HTTParty response
    mock_response = {
      "output_text" => "Image analysis complete"
    }

    HTTParty.stub(:post, mock_response) do
      post reviews_path, params: { image: test_image }
    end

    assert_response :success
    assert_select ".response-content", "Image analysis complete"
  end

  test "should create review with both text and image" do
    # Create a test image file
    test_image = fixture_file_upload("test_image.jpg", "image/jpeg")

    # Mock HTTParty response
    mock_response = {
      "output_text" => "Combined analysis complete"
    }

    HTTParty.stub(:post, mock_response) do
      post reviews_path, params: { prompt: "Analyze this image", image: test_image }
    end

    assert_response :success
    assert_select ".response-content", "Combined analysis complete"
  end

  test "should show error when no content provided" do
    post reviews_path, params: {}

    assert_response :success
    assert_select ".alert", "Please provide text and/or an image."
  end

  test "should handle API error response" do
    # Mock HTTParty error response
    mock_response = OpenStruct.new(
      success?: false,
      code: 400,
      "error" => { "message" => "Invalid API key" }
    )

    HTTParty.stub(:post, mock_response) do
      post reviews_path, params: { prompt: "Test prompt" }
    end

    assert_response :success
    assert_select ".error-content", "Invalid API key"
  end

  test "should handle network error" do
    # Mock HTTParty to raise an exception
    HTTParty.stub(:post) do
      raise StandardError, "Network error"
    end

    post reviews_path, params: { prompt: "Test prompt" }

    assert_response :success
    assert_select ".error-content", "Network error"
  end

  test "should handle fallback response parsing" do
    # Mock response with fallback structure
    mock_response = {
      "choices" => [
        {
          "message" => {
            "content" => "Fallback response"
          }
        }
      ]
    }

    HTTParty.stub(:post, mock_response) do
      post reviews_path, params: { prompt: "Test prompt" }
    end

    assert_response :success
    assert_select ".response-content", "Fallback response"
  end

  private

  def fixture_file_upload(filename, content_type)
    # Create a temporary file for testing
    temp_file = Tempfile.new([filename.split('.').first, filename.split('.').last])
    temp_file.write("fake image content")
    temp_file.rewind

    ActionDispatch::Http::UploadedFile.new(
      tempfile: temp_file,
      filename: filename,
      type: content_type
    )
  end
end
