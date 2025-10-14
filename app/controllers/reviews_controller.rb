class ReviewsController < ApplicationController
  require "httparty"
  require "json"
  protect_from_forgery with: :exception, except: [:search_suggestions]

  def index
  end

  def search_suggestions
    query = params[:query]
    Rails.logger.info "🔍 SEARCH_SUGGESTIONS: Received query='#{query}'"

    suggestions = search_omdb_for_suggestions(query)
    Rails.logger.info "🔍 SEARCH_SUGGESTIONS: Returning #{suggestions.length} suggestions: #{suggestions.inspect}"

    render json: { suggestions: suggestions }
  end

  def create
    Rails.logger.info "🔍 CREATE: Received params: #{params.inspect}"
    Rails.logger.info "🔍 CREATE: Prompt parameter: '#{params[:prompt]}'"
    Rails.logger.info "🔍 CREATE: Review parameters: #{params[:review]}"

    @prompt = params[:prompt].to_s.strip
    Rails.logger.info "🔍 CREATE: Processed prompt: '#{@prompt}'"

    if @prompt.blank?
      Rails.logger.warn "🔍 CREATE: Blank prompt received, showing error"
      flash.now[:alert] = "Please enter a movie or TV show title."
      return render :index
    end

    # Check if we're already processing this request (prevent duplicate submissions)
    cache_key = "processing_#{@prompt}_#{session.id}"
    if Rails.cache.exist?(cache_key)
      Rails.logger.warn "🔍 CREATE: Duplicate submission detected for '#{@prompt}', ignoring"
      flash.now[:alert] = "Request already being processed. Please wait..."
      return render :index
    end

    # Mark this request as being processed
    Rails.cache.write(cache_key, true, expires_in: 30.seconds)

    # First, check if we already have a review for this title/year combination
    cached_review = find_cached_review(@prompt)
    if cached_review
      Rails.logger.info "Caching: Serving cached review #{cached_review.id} for prompt '#{@prompt}'"
      @movie_data = cached_review.complete_review_data
      Rails.logger.info "Caching: Movie data keys: #{@movie_data.keys}"
      Rails.logger.info "Caching: Metadata title: #{@movie_data.dig('metadata', 'title')}"
      return render :index
    end

    # Check if this looks like a specific selection (contains year in parentheses)
    if @prompt.match?(/\(\d{4}\)/) || @prompt.match?(/\d{4}/)
      Rails.logger.info "Specific selection detected: '#{@prompt}' - proceeding directly to analysis"
      perform_full_analysis(@prompt)
      return render :index
    end

    # Since we now have real-time search suggestions, we don't need to show suggestions
    # in the create action. Instead, we'll try to analyze the title directly.
    # If it fails, the user can use the real-time search to find the correct title.

    Rails.logger.info "💰 COST SAVINGS: Attempting direct analysis for '#{@prompt}'"
    perform_analysis_with_web_search(@prompt)
    render :index
  ensure
    # Clear the processing flag
    Rails.cache.delete(cache_key)
  end

  private

  def search_omdb_for_suggestions(prompt)
    return [] if ENV['OMDB_API_KEY'].blank?

    Rails.logger.info "🔍 OMDB: Searching for suggestions for '#{prompt}'"

    # Clean the prompt for OMDB search
    clean_prompt = prompt.gsub(/[()]/, '').strip
    search_query = URI.encode_www_form_component(clean_prompt)
    search_url = "http://www.omdbapi.com/?apikey=#{ENV['OMDB_API_KEY']}&s=#{search_query}&type=movie&page=1"

    Rails.logger.info "🔍 OMDB: Making request to: #{search_url}"

    begin
      response = HTTParty.get(search_url, timeout: 10)
      Rails.logger.info "🔍 OMDB: Response received - Status: #{response.code}, Body length: #{response.body.length}"

      if response.success? && response['Response'] == 'True' && response['Search']
        results = response['Search']
        suggestions = results.map { |result| "#{result['Title']} (#{result['Year']})" }

        Rails.logger.info "🔍 OMDB: Found #{results.length} results"

        if results.length > 1
          Rails.logger.info "🔍 OMDB: Returning #{[results.length, 5].min} suggestions: #{suggestions.first(5).inspect}"
          suggestions.first(5) # Limit to 5 suggestions
        elsif results.length == 1
          Rails.logger.info "🔍 OMDB: Returning single result: #{suggestions.first}"
          suggestions
        else
          Rails.logger.info "🔍 OMDB: No results found for '#{prompt}'"
          []
        end
      else
        Rails.logger.info "🔍 OMDB: No results found for '#{prompt}' - Response: #{response['Response']}, Error: #{response['Error']}"
        []
      end
    rescue => e
      Rails.logger.warn "🔍 OMDB: Search failed for '#{prompt}': #{e.message}"
      []
    end
  end

  def get_omdb_ratings(title, year)
    return {} if ENV['OMDB_API_KEY'].blank?

    Rails.logger.info "OMDB: Getting detailed ratings for '#{title}' (#{year})"

    # Clean the title for OMDB search
    clean_title = title.gsub(/[()]/, '').strip
    search_query = URI.encode_www_form_component(clean_title)
    search_url = "http://www.omdbapi.com/?apikey=#{ENV['OMDB_API_KEY']}&t=#{search_query}&y=#{year}&plot=short"

    begin
      response = HTTParty.get(search_url, timeout: 10)
      Rails.logger.info "🔍 DEBUG: OMDB detailed response: #{response.code} - #{response.body[0..500]}"

      if response.success? && response['Response'] == 'True' && response['Title']
        ratings = {}

        if response['Ratings']
          response['Ratings'].each do |rating|
            source = rating['Source']
            value = rating['Value']

            case source
            when 'Rotten Tomatoes'
              # Extract percentage from "85%" or "85%"
              if value.match(/(\d+)%/)
                ratings['rotten_tomatoes'] = {
                  'approval_percentage' => "#{$1}%",
                  'average_rating' => "#{$1}%"
                }
              end
            when 'Metacritic'
              # Extract score from "70/100" or "70"
              if value.match(/(\d+)/)
                score = $1.to_i
                interpretation = case score
                                when 81..100 then "Universal acclaim"
                                when 61..80 then "Generally favorable reviews"
                                when 40..60 then "Mixed or average reviews"
                                when 20..39 then "Generally unfavorable reviews"
                                else "Overwhelming dislike"
                                end
                ratings['metacritic'] = {
                  'score' => score.to_s,
                  'interpretation' => interpretation
                }
              end
            when 'Internet Movie Database'
              # Extract rating from "7.5/10"
              if value.match(/(\d+\.?\d*)\/10/)
                ratings['imdb'] = {
                  'rating' => $1,
                  'max_rating' => '10'
                }
              end
            end
          end
        end

        # Add CinemaScore if available (OMDB doesn't typically have this)
        ratings['cinema_score'] = 'N/A'

        Rails.logger.info "🔍 DEBUG: Extracted OMDB ratings: #{ratings}"
        return ratings
      else
        Rails.logger.info "OMDB: No detailed data found for '#{title}' (#{year})"
        return {}
      end
    rescue => e
      Rails.logger.warn "OMDB ratings lookup failed: #{e.message}"
      return {}
    end
  end

  def perform_analysis_with_web_search(prompt)
    api_key = ENV.fetch('OPENAI_API_KEY', '')
    if api_key.blank? || api_key == 'sk-your-key-here'
      @error = "OpenAI API key not configured. Please set OPENAI_API_KEY in your .env file."
      return
    end

    Rails.logger.info "GPT-4o-web: Performing analysis with web search for '#{prompt}'"

    system_prompt = build_system_prompt
    user_message = "Analyze this movie/TV show: '#{prompt}'. This might be a recent release (2024-2025) or upcoming title. Use web search to find current information about this title. IMPORTANT: If there are multiple versions of this title, you MUST return an error object with suggestions instead of trying to pick the 'best' one. Return: {\"error\": \"multiple_options\", \"message\": \"Multiple versions found\", \"suggestions\": [\"Title 1 (Year)\", \"Title 2 (Year)\", \"Title 3 (Year)\"]}. HOWEVER, if the user has specified a year, proceed with analysis of that specific version. Return ONLY the JSON response."

    payload = {
      model: "gpt-4o",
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

    begin
      response = HTTParty.post(
        "https://api.openai.com/v1/chat/completions",
        headers: {
          "Authorization" => "Bearer #{api_key}",
          "Content-Type" => "application/json"
        },
        body: payload.to_json,
        timeout: 120
      )

      if response.success?
        content = response.dig("choices", 0, "message", "content")
        finish_reason = response.dig("choices", 0, "finish_reason")

        if content.blank?
          if finish_reason == "content_filter"
            @error = handle_content_filter_error(@prompt)
          else
            @error = "We couldn't find any information about '#{@prompt}'. Please try using the search suggestions above or check your spelling."
          end
          return
        end

        if content.match?(/I will|I'll|Please wait|hold on|working on|gathering|searching/i)
          @error = "AI is still processing. Please try again in a moment."
          return
        end

        json_match = content.match(/```json\s*(\{.*?\})\s*```/m)
        if json_match
          json_string = json_match[1]
          parsed_response = JSON.parse(json_string) rescue nil
        else
          parsed_response = JSON.parse(content) rescue nil
        end

        if parsed_response&.dig("error")
          if parsed_response["error"] == "multiple_options"
            @error = "Multiple versions found! Please use the search suggestions above to select the correct title."
          else
            @error = parsed_response["message"]
          end
        elsif parsed_response
          # Check if the AI provided analysis for an ambiguous title and provide options
          title = parsed_response.dig('metadata', 'title')
          if title && is_ambiguous_title?(title, @prompt)
            @error = "Multiple versions found! Please use the search suggestions above to select the correct title."
            else
              @movie_data = parsed_response
              poster_url = fetch_movie_poster(parsed_response.dig('metadata', 'title'), parsed_response.dig('metadata', 'year'))
              @movie_data['poster_url'] = poster_url

            # Cache the review data
            cache_review_data(parsed_response, poster_url)
          end
        else
          @error = "Invalid response format from AI. Please try again."
        end
      else
        error_body = JSON.parse(response.body) rescue {}
        @error = error_body.dig("error", "message") || "HTTP #{response.code}"
      end
    rescue => e
      @error = e.message
    end
  end

  def perform_full_analysis(prompt)
    api_key = ENV.fetch('OPENAI_API_KEY', '')
    if api_key.blank? || api_key == 'sk-your-key-here'
      @error = "OpenAI API key not configured. Please set OPENAI_API_KEY in your .env file."
      return
    end

    Rails.logger.info "GPT-4o: Performing full analysis for '#{prompt}'"

    system_prompt = build_system_prompt
    user_message = "Analyze this movie/TV show: '#{prompt}'. IMPORTANT: If there are multiple versions of this title (like multiple Titanic movies, Star Wars films, etc.), you MUST return an error object with suggestions instead of trying to pick the 'best' one. Return: {\"error\": \"multiple_options\", \"message\": \"Multiple versions found\", \"suggestions\": [\"Title 1 (Year)\", \"Title 2 (Year)\", \"Title 3 (Year)\"]}. HOWEVER, if the user has specified a year (like 'Titanic (1953)' or 'Titanic 1997'), proceed with analysis of that specific version. Return ONLY the JSON response."

    payload = {
      model: "gpt-4o",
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

    begin
      response = HTTParty.post(
        "https://api.openai.com/v1/chat/completions",
        headers: {
          "Authorization" => "Bearer #{api_key}",
          "Content-Type" => "application/json"
        },
        body: payload.to_json,
        timeout: 120
      )

      if response.success?
        content = response.dig("choices", 0, "message", "content")
        finish_reason = response.dig("choices", 0, "finish_reason")

        if content.blank?
          if finish_reason == "content_filter"
            @error = handle_content_filter_error(@prompt)
          else
            @error = "We couldn't find any information about '#{@prompt}'. Please try using the search suggestions above or check your spelling."
          end
          return
        end

        if content.match?(/I will|I'll|Please wait|hold on|working on|gathering|searching/i)
          @error = "AI is still processing. Please try again in a moment."
          return
        end

        json_match = content.match(/```json\s*(\{.*?\})\s*```/m)
        if json_match
          json_string = json_match[1]
          parsed_response = JSON.parse(json_string) rescue nil
        else
          parsed_response = JSON.parse(content) rescue nil
        end

        if parsed_response&.dig("error")
          if parsed_response["error"] == "multiple_options"
            @error = "Multiple versions found! Please use the search suggestions above to select the correct title."
          else
            @error = parsed_response["message"]
          end
        elsif parsed_response
          # Check if the AI provided analysis for an ambiguous title and provide options
          title = parsed_response.dig('metadata', 'title')
          if title && is_ambiguous_title?(title, @prompt)
            @error = "Multiple versions found! Please use the search suggestions above to select the correct title."
          else
            @movie_data = parsed_response
            poster_url = fetch_movie_poster(parsed_response.dig('metadata', 'title'), parsed_response.dig('metadata', 'year'))
            @movie_data['poster_url'] = poster_url

            # Cache the review data
            cache_review_data(parsed_response, poster_url)
          end
        else
          @error = "Invalid response format from AI. Please try again."
        end
      else
        error_body = JSON.parse(response.body) rescue {}
        @error = error_body.dig("error", "message") || "HTTP #{response.code}"
      end
    rescue => e
      @error = e.message
    end
  end

  def find_cached_review(prompt)
    # Extract title and year from prompt
    title, year = extract_title_and_year(prompt)
    Rails.logger.info "Caching: Looking for title='#{title}', year='#{year}' from prompt='#{prompt}'"

    return nil unless title && year

    # Find metadata record
    metadata = Metadata.find_by_title_and_year(title, year)
    Rails.logger.info "Caching: Found metadata=#{metadata&.id} for '#{title}' (#{year})"

    return nil unless metadata

    # Find existing review
    review = Review.find_by_metadata(metadata)
    Rails.logger.info "Caching: Found review=#{review&.id} for metadata=#{metadata.id}"

    if review
      # Check if the cached data is complete (has real ratings, not just "N/A")
      if data_is_incomplete?(review)
        Rails.logger.info "Caching: Data is incomplete, attempting to fill missing data..."
        attempt_to_complete_data(review, title, year)
      end
    end

    review
  end

  def data_is_incomplete?(review)
    aggregated_data = review.aggregated_review_data

    # Check if ratings are missing or just "N/A"
    rotten_tomatoes = aggregated_data.dig('rotten_tomatoes', 'approval_percentage')
    metacritic = aggregated_data.dig('metacritic', 'score')

    # Data is incomplete if key ratings are missing or "N/A"
    incomplete = (
      rotten_tomatoes.blank? || rotten_tomatoes == 'N/A' ||
      metacritic.blank? || metacritic == 'N/A'
    )

    Rails.logger.info "Caching: Data completeness check - RT: #{rotten_tomatoes}, MC: #{metacritic}, Incomplete: #{incomplete}"
    incomplete
  end

  def attempt_to_complete_data(review, title, year)
    Rails.logger.info "Caching: Attempting to complete data for '#{title}' (#{year})"

    # Try to get OMDB ratings
    omdb_ratings = get_omdb_ratings(title, year)

    if omdb_ratings.any?
      Rails.logger.info "💰 COST SAVINGS: Found OMDB ratings to complete cached data - saved ~$0.02"

      # Update the review with OMDB ratings
      aggregated_data = review.aggregated_review_data.dup
      aggregated_data.merge!(omdb_ratings)

      # Update the review record
      review.update(aggregated_review_json: aggregated_data.to_json)

      Rails.logger.info "Caching: Successfully updated cached data with OMDB ratings"
    else
      Rails.logger.info "Caching: No OMDB ratings available to complete data"
    end
  end

  def extract_title_and_year(prompt)
    # Try to extract year from parentheses first (e.g., "Movie Title (2023)")
    year_match = prompt.match(/\((\d{4})\)/)
    if year_match
      year = year_match[1].to_i
      title = prompt.gsub(/\s*\(\d{4}\)\s*$/, '').strip
      Rails.logger.info "🔍 DEBUG: Extracted title='#{title}', year='#{year}' from prompt='#{prompt}'"
      return [title, year]
    end

    # Try to extract year from end of string (e.g., "Movie Title 2023")
    year_match = prompt.match(/\b(19|20)\d{2}\b/)
    if year_match
      year = year_match[0].to_i
      title = prompt.gsub(/\s*\b(19|20)\d{2}\b\s*$/, '').strip
      Rails.logger.info "🔍 DEBUG: Extracted title='#{title}', year='#{year}' from prompt='#{prompt}'"
      return [title, year]
    end

    # No year found
    Rails.logger.info "🔍 DEBUG: Extracted title='#{prompt}', year='' from prompt='#{prompt}'"
    [prompt, nil]
  end

  def cache_review_data(api_response, poster_url)
    return unless api_response&.dig('metadata', 'title') && api_response&.dig('metadata', 'year')

    title = api_response['metadata']['title']
    year = api_response['metadata']['year']

    # Find or create metadata record
    metadata = Metadata.find_or_create_with_poster(title, year, api_response['metadata']['director'], poster_url)

    # Create review record if it doesn't exist
    unless Review.find_by_metadata(metadata)
      # Always try to get OMDB ratings first for new reviews
      omdb_ratings = get_omdb_ratings(title, year)

      # If we have OMDB ratings, merge them into the API response
      if omdb_ratings.any?
        Rails.logger.info "💰 COST SAVINGS: Using OMDB ratings instead of GPT - saved ~$0.02"

        # Create a modified response with OMDB ratings
        modified_response = api_response.dup
        modified_response['aggregated_review'] = omdb_ratings

        Review.create_from_api_response(metadata, modified_response, poster_url)
      else
        # Fall back to original API response
        Review.create_from_api_response(metadata, api_response, poster_url)
      end
    end
  end

  def fetch_movie_poster(title, year)
    return nil if title.blank? || year.blank?

    # Try OMDB first
    omdb_poster = fetch_from_omdb(title, year)
    return omdb_poster if omdb_poster.present?

    # Fallback to a default poster or nil
    nil
  end

  def fetch_from_omdb(title, year)
    return nil if ENV['OMDB_API_KEY'].blank?

    clean_title = title.gsub(/[()]/, '').strip
    search_query = URI.encode_www_form_component(clean_title)
    search_url = "http://www.omdbapi.com/?apikey=#{ENV['OMDB_API_KEY']}&t=#{search_query}&y=#{year}&plot=short"

      begin
        response = HTTParty.get(search_url, timeout: 10)
      if response.success? && response['Response'] == 'True' && response['Poster'] && response['Poster'] != 'N/A'
        return response['Poster']
      end
    rescue => e
      Rails.logger.warn "OMDB poster lookup failed: #{e.message}"
    end

    nil
  end

  def malicious_input?(input)
    return true if input.blank?

    # Check for common injection patterns
    dangerous_patterns = [
      /<script/i,
      /javascript:/i,
      /on\w+\s*=/i,
      /eval\s*\(/i,
      /expression\s*\(/i,
      /vbscript:/i,
      /data:/i,
      /blob:/i
    ]

    dangerous_patterns.any? { |pattern| input.match?(pattern) }
  end

  def build_system_prompt
    "You are a movie and TV show content analysis expert. Your job is to provide comprehensive reviews that help parents and viewers make informed decisions about media content.

    IMPORTANT INSTRUCTIONS:
    1. Return ONLY valid JSON - no explanations, no markdown, no additional text
    2. If you cannot find information about the title, return: {\"error\": \"not_found\", \"message\": \"Could not find information about this title. Please check the spelling or try a different title.\"}
    3. If there are multiple versions of a title, return: {\"error\": \"multiple_options\", \"message\": \"Multiple versions found\", \"suggestions\": [\"Title 1 (Year)\", \"Title 2 (Year)\"]}
    4. Use web search to find current information about recent releases (2024-2025)
    5. Focus on content analysis and user reviews - platform ratings will be provided separately

    REQUIRED JSON STRUCTURE:
    {
      \"metadata\": {
        \"title\": \"Movie/TV Show Title\",
        \"year\": YYYY,
        \"director\": \"Director Name\",
        \"writer\": \"Writer Name\",
        \"cast\": [\"Actor 1\", \"Actor 2\", \"Actor 3\"],
        \"runtime_minutes\": XXX,
        \"country\": \"Country\",
        \"language\": \"Language\",
        \"mpa_rating\": \"Rating\",
        \"budget_millions_usd\": XXX,
        \"box_office_gross_millions_usd\": XXX
      },
      \"aggregated_review\": {
        \"rotten_tomatoes\": {\"approval_percentage\": \"XX%\", \"average_rating\": \"XX%\"},
        \"metacritic\": {\"score\": \"XX\", \"interpretation\": \"Description\"},
        \"cinema_score\": \"X\",
        \"summary\": \"Brief summary of critical reception\"
      },
      \"review\": {
        \"viewer_summary\": \"What most people think about this movie/TV show\",
        \"parent_guidance\": [\"Three specific things parents should know\", \"Second important point\", \"Third key consideration\"]
      },
      \"categorical_scores\": {
        \"violence\": X,
        \"drugs\": X,
        \"drinking\": X,
        \"identity_and_representation\": X,
        \"sexual_content\": X,
        \"language\": X,
        \"overall_content_score\": X
      },
      \"analysis_by_category\": {
        \"violence\": \"Detailed analysis of violent content\",
        \"drugs\": \"Analysis of drug-related content\",
        \"drinking\": \"Analysis of alcohol-related content\",
        \"identity_and_representation\": \"Analysis of diversity and representation\",
        \"sexual_content\": \"Analysis of sexual content\",
        \"language\": \"Analysis of language and profanity\",
        \"overall_content_score\": \"Overall assessment and recommendation\"
      }
    }

    SCORING SYSTEM (1-5 scale):
    - 1: Minimal/None
    - 2: Mild/Light
    - 3: Moderate/Some
    - 4: Strong/Frequent
    - 5: Extreme/Excessive

    - NOTE: Platform ratings (Rotten Tomatoes, Metacritic, CinemaScore) will be automatically provided by OMDB when available - focus on content analysis and user reviews
    - For recent releases (2024-2025), use web search to find current information
    - Be thorough but concise in your analysis
    - Provide actionable guidance for parents and viewers"
  end

  def handle_content_filter_error(prompt)
    "We couldn't analyze '#{prompt}' due to content filtering. This might be because:\n\n" +
    "• The title contains sensitive content\n" +
    "• The movie/TV show is not appropriate for analysis\n" +
    "• There was an issue with the content filter\n\n" +
    "Please try:\n" +
    "• Checking your spelling\n" +
    "• Using the full movie title\n" +
    "• Searching for a different movie or TV show"
  end

  def is_ambiguous_title?(title, prompt)
    return false if title.blank? || prompt.blank?

    # If the prompt contains a year in parentheses or specific year, it's not ambiguous
    if prompt.match?(/\(\d{4}\)/) || prompt.match?(/\b(19|20)\d{2}\b/) || prompt.match?(/\d{4}/)
      return false
    end

    # Check if the title is commonly ambiguous
    ambiguous_titles = [
      'titanic', 'batman', 'superman', 'spiderman', 'avengers', 'starwars',
      'lordoftherings', 'halloween', 'fridaythe13th', 'nightmareonelmstreet',
      'scream', 'texaschainsaw', 'exorcist', 'poltergeist', 'conjuring',
      'insidious', 'annabelle', 'it', 'sinister', 'paranormalactivity'
    ]

    prompt_clean = prompt.downcase.gsub(/[^a-z0-9]/, '')
    ambiguous_titles.any? { |ambiguous| prompt_clean.include?(ambiguous) }
  end
end
