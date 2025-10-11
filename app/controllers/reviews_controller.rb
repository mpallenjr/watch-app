class ReviewsController < ApplicationController
  require "httparty"
  require "json"
  require "base64"
  protect_from_forgery with: :exception

  def new
  end

  def create
    @prompt = params[:prompt].to_s
    uploaded_io = params[:image]

    content = []
    content << { type: "input_text", text: @prompt } if @prompt.present?

    if uploaded_io.present?
      # Read the uploaded image entirely in-memory (no persistence)
      data = Base64.strict_encode64(uploaded_io.read)
      mime = uploaded_io.content_type.presence || "image/jpeg"
      content << { type: "input_image", image: { data: data, mime_type: mime } }
    end

    if content.empty?
      flash.now[:alert] = "Please provide text and/or an image."
      return render :new
    end

    payload = {
      model: ENV.fetch("OPENAI_MODEL", "gpt-4o-mini"),
      input: [
        {
          role: "user",
          content: content
        }
      ]
    }

    begin
      response = HTTParty.post(
        "https://api.openai.com/v1/responses",
        headers: {
          "Authorization" => "Bearer #{ENV.fetch('OPENAI_API_KEY')}",
          "Content-Type" => "application/json"
        },
        body: payload.to_json,
        timeout: 120
      )

      if response.success?
        # Prefer Responses API field; fallbacks keep this example robust
        @result_text =
          response["output_text"] ||
          response.dig("output", 0, "content", 0, "text") ||
          response.dig("choices", 0, "message", "content") ||
          response.body
      else
        @error = response.dig("error", "message") || "HTTP #{response.code}"
      end
    rescue => e
      @error = e.message
    end

    render :new
  end
end
