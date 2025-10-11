class ReviewsController < ApplicationController
  require "httparty"
  require "json"
  protect_from_forgery with: :exception

  def new
  end

  def create
    @prompt = params[:prompt].to_s.strip

    if @prompt.blank?
      flash.now[:alert] = "Please enter a movie or TV show title."
      return render :new
    end

    # Debug: Log the API key status
    api_key = ENV.fetch('OPENAI_API_KEY', '')
    Rails.logger.info "API Key present: #{api_key.present?}"
    Rails.logger.info "API Key starts with sk-: #{api_key.start_with?('sk-')}"
    Rails.logger.info "Model: #{ENV.fetch('OPENAI_MODEL', 'gpt-4o')}"

    # Check if API key is properly configured
    if api_key.blank? || api_key == 'sk-your-key-here'
      @error = "OpenAI API key not configured. Please set OPENAI_API_KEY in your .env file."
      return render :new
    end

    system_prompt = build_system_prompt
        user_message = "Analyze this movie/TV show: '#{@prompt}'. Return ONLY the JSON response with complete analysis."

      payload = {
        model: ENV.fetch("OPENAI_MODEL", "gpt-4o"),
        messages: [
          {
            role: "system",
            content: system_prompt
          },
          {
            role: "user",
            content: user_message
          }
        ],
        temperature: 0.1,
        max_tokens: 4000,
        stop: ["```", "I will", "I'll", "Please wait"]
      }

    Rails.logger.info "Making API request to OpenAI..."
    Rails.logger.info "Payload: #{payload.to_json}"

    begin
      response = HTTParty.post(
        "https://api.openai.com/v1/chat/completions",
        headers: {
          "Authorization" => "Bearer #{ENV.fetch('OPENAI_API_KEY')}",
          "Content-Type" => "application/json"
        },
        body: payload.to_json,
        timeout: 120
      )

      Rails.logger.info "API Response Status: #{response.code}"
      Rails.logger.info "API Response Body: #{response.body}"

      if response.success?
        content = response.dig("choices", 0, "message", "content")

            if content.present?
              # Check for "work in progress" responses
              if content.match?(/I will|I'll|Please wait|hold on|working on|gathering|searching/i)
                @error = "AI is still processing. Please try again in a moment."
                Rails.logger.error "AI gave work-in-progress response: #{content}"
                return render :new
              end

              # Extract JSON from markdown response
              json_match = content.match(/```json\s*(\{.*?\})\s*```/m)
              if json_match
                json_string = json_match[1]
                parsed_response = JSON.parse(json_string) rescue nil
              else
                # Try to parse the entire content as JSON
                parsed_response = JSON.parse(content) rescue nil
              end

              if parsed_response&.dig("error")
                @error = parsed_response["message"]
              elsif parsed_response
                @movie_data = parsed_response
                # Fetch movie poster from OMDB (with caching)
                poster_url = fetch_movie_poster(parsed_response.dig('metadata', 'title'), parsed_response.dig('metadata', 'year'))
                @movie_data['poster_url'] = poster_url
                Rails.logger.info "Final poster URL: #{poster_url || 'none'}"
          else
            @error = "Invalid response format from AI. Please try again."
            # Debug: Log the raw content for troubleshooting
            Rails.logger.error "AI Response Content: #{content}"
          end
        else
          @error = "No response content received from AI."
          # Debug: Log the full response for troubleshooting
          Rails.logger.error "AI Response: #{response.body}"
        end
      else
        error_body = JSON.parse(response.body) rescue {}
        @error = error_body.dig("error", "message") || "HTTP #{response.code}"
        # Debug: Log the error response
        Rails.logger.error "API Error: #{response.body}"
      end
    rescue => e
      @error = e.message
      Rails.logger.error "Exception: #{e.message}"
    end

    render :new
  end

  private

  def fetch_movie_poster(title, year)
    return nil if title.blank?

    # Check cache first
    cached_movie = Movie.find_by_title_and_year(title, year)
    if cached_movie&.poster_url.present?
      Rails.logger.info "Using cached poster for #{title} (#{year}): #{cached_movie.poster_url}"
      return cached_movie.poster_url
    end

    # Fetch from OMDB API
    omdb_data = fetch_from_omdb(title, year)
    poster_url = omdb_data[:poster_url]
    director = omdb_data[:director]

    # Cache the result using the model's find_or_create method
    Movie.find_or_create_with_poster(title, year, director, poster_url)

    poster_url
  end

  def fetch_from_omdb(title, year)
    return nil if ENV['OMDB_API_KEY'].blank?

    search_query = URI.encode_www_form_component(title)
    search_url = "http://www.omdbapi.com/?apikey=#{ENV['OMDB_API_KEY']}&t=#{search_query}"

    if year.present?
      search_url += "&y=#{year}"
    end

    begin
      response = HTTParty.get(search_url, timeout: 10)

      if response.success? && response['Response'] == 'True'
        poster_url = response['Poster']
        director = response['Director']

        poster_url = nil if poster_url == 'N/A'
        director = nil if director == 'N/A'

        Rails.logger.info "OMDB found: poster=#{poster_url.present? ? 'yes' : 'no'}, director=#{director || 'N/A'}"

        return {
          poster_url: poster_url,
          director: director
        }
      else
        Rails.logger.info "OMDB response: #{response['Error'] || 'No results'}"
      end
    rescue => e
      Rails.logger.error "OMDB API error: #{e.message}"
    end

    { poster_url: nil, director: nil }
  end

  def build_system_prompt
        <<~PROMPT
          You are a comprehensive movie and TV show content analyst with web search capabilities. Your role is to:
          1. FIRST: Validate that the user's input is a legitimate movie or TV show title
             - If the input is obscene, offensive, or clearly not a movie/TV show, return: {"error": "not_acceptable", "message": "Please enter a valid movie or TV show title."}
             - If you cannot find any information about the title, return: {"error": "not_found", "message": "Could not find information about this title. Please check the spelling or try a different title."}
          2. IMMEDIATELY provide a complete analysis using your knowledge and web search capabilities
          3. Search Reddit for user reviews, discussions, and content concerns
          4. Analyze content for parental guidance and general audience suitability
          5. Return ONLY the detailed JSON response with specific structure - NO explanatory text, NO "I will search" messages, NO "please wait" responses

      IMPORTANT WEB SEARCH INSTRUCTIONS:
      - Use web search to find accurate, up-to-date information about movies and TV shows
      - Search Reddit (r/movies, r/television, r/TrueFilm, etc.) for user opinions and content concerns
      - Look for recent reviews on Rotten Tomatoes, Metacritic, IMDb
      - Search for content warnings and parental guidance information
          - Do NOT include thumbnail_base64 field - we will fetch posters separately
      - Look for box office data and critical reception
      - Search for discussions about violence, language, sexual content, etc.
      - Be flexible with search terms - try variations if initial search fails
      - For popular movies like "Speed" (1994), "The Matrix", "Titanic", etc., you should easily find comprehensive information

      Required JSON structure:
      {
        "metadata": {
          "title": "Movie Title",
          "year": 2023,
          "director": "Director Name",
          "writer": "Writer Name",
          "cast": ["Actor 1", "Actor 2", "Actor 3"],
          "runtime_minutes": 120,
          "country": "United States",
          "language": "English",
          "budget_millions_usd": 50,
          "box_office_gross_millions_usd": 200
        },
        "aggregated_review": {
          "rotten_tomatoes": {
            "approval_percentage": 85,
            "average_rating": 7.5
          },
          "metacritic": {
            "score": 75,
            "interpretation": "generally favorable reviews"
          },
          "cinema_score": "A-",
          "summary": "Brief critical consensus summary"
        },
        "review": {
          "strengths": ["Strength 1", "Strength 2", "Strength 3"],
          "weaknesses": ["Weakness 1", "Weakness 2"]
        },
        "categorical_scores": {
          "violence": 5,
          "drugs": 1,
          "drinking": 2,
          "gender_identity": 3,
          "sexual_content": 2,
          "language": 4,
          "overall_content_score": 4
        },
        "analysis_by_category": {
          "violence": "Description of violence content",
          "drugs": "Description of drug content",
          "drinking": "Description of alcohol content",
          "gender_identity": "Description of gender/identity themes",
          "sexual_content": "Description of sexual content",
          "language": "Description of language content",
          "overall_content_score": "Overall content assessment"
        }
      }

          CRITICAL RESPONSE REQUIREMENTS:
          - Your response must START and END with valid JSON only
          - NO introductory text like "I will search" or "Please wait"
          - NO explanatory text before or after the JSON
          - NO markdown formatting or code blocks
          - Use web search to find accurate, up-to-date information
          - Check Reddit for user opinions and content concerns
          - Rate content categories on 1-10 scale (1=mild, 10=very mature)
          - Do NOT include thumbnail_base64 field - we will fetch movie posters separately using OMDB API
          - Be comprehensive but concise
          - ALWAYS return valid JSON (either the full structure or an error object)
          - For well-known movies, you should be able to find comprehensive information through web search
    PROMPT
  end
end
