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

    # First, check if we already have a review for this title/year combination
    cached_review = find_cached_review(@prompt)
    if cached_review
      Rails.logger.info "Caching: Serving cached review #{cached_review.id} for prompt '#{@prompt}'"
      @movie_data = cached_review.complete_review_data
      Rails.logger.info "Caching: Movie data keys: #{@movie_data.keys}"
      Rails.logger.info "Caching: Metadata title: #{@movie_data.dig('metadata', 'title')}"
      return render :new
    end

    # Check if this looks like a specific selection (contains year in parentheses)
    if @prompt.match?(/\(\d{4}\)/) || @prompt.match?(/\d{4}/)
      Rails.logger.info "Specific selection detected: '#{@prompt}' - proceeding directly to analysis"
      perform_full_analysis(@prompt)
      return render :new
    end

    # Try cheaper alternatives first for ambiguous searches
    Rails.logger.info "💰 COST SAVINGS: Starting with FREE OMDB search for '#{@prompt}'"
    omdb_suggestions = search_omdb_for_suggestions(@prompt)
    if omdb_suggestions.any?
      Rails.logger.info "💰 COST SAVINGS: Found suggestions via OMDB (FREE) - saved ~$0.06"
      @error = handle_multiple_options_error(omdb_suggestions)
      return render :new
    end

    # If OMDB fails, try GPT-4o-mini for suggestions
    Rails.logger.info "💰 COST SAVINGS: Trying GPT-4o-mini (~$0.001) instead of GPT-4o (~$0.06)"
    mini_suggestions = search_with_gpt4o_mini(@prompt)
    if mini_suggestions.any?
      Rails.logger.info "💰 COST SAVINGS: Found suggestions via GPT-4o-mini (~$0.001) - saved ~$0.059"
      @error = handle_multiple_options_error(mini_suggestions)
      return render :new
    end

    # Finally, use GPT-4o for full analysis
    Rails.logger.info "💰 COST SAVINGS: Using GPT-4o (~$0.06) for full analysis - no cheaper alternatives found"
    perform_full_analysis(@prompt)
    render :new
  end

  private

  def search_omdb_for_suggestions(prompt)
    return [] if ENV['OMDB_API_KEY'].blank?

    Rails.logger.info "OMDB: Searching for suggestions for '#{prompt}'"

    # Clean the prompt for OMDB search
    clean_prompt = prompt.gsub(/[()]/, '').strip

    # Try OMDB search
    search_query = URI.encode_www_form_component(clean_prompt)
    search_url = "http://www.omdbapi.com/?apikey=#{ENV['OMDB_API_KEY']}&s=#{search_query}"

    begin
      response = HTTParty.get(search_url, timeout: 10)

      if response.success? && response['Response'] == 'True' && response['Search']
        results = response['Search']

        # If we get multiple results, return them as suggestions
        if results.length > 1
          suggestions = results.map do |result|
            title = result['Title']
            year = result['Year']
            "#{title} (#{year})"
          end.uniq.first(5)

          Rails.logger.info "OMDB: Found #{suggestions.length} suggestions: #{suggestions}"
          return suggestions
        end
      end
    rescue => e
      Rails.logger.warn "OMDB search failed: #{e.message}"
    end

    []
  end

  def search_with_gpt4o_mini(prompt)
    api_key = ENV.fetch('OPENAI_API_KEY', '')
    return [] if api_key.blank? || api_key == 'sk-your-key-here'

    Rails.logger.info "GPT-4o-mini: Searching for suggestions for '#{prompt}'"

    # Simple prompt for suggestions only
    user_message = "Find movies or TV shows with the title '#{prompt}'. If there are multiple versions, return ONLY a JSON array of suggestions like: [\"Title 1 (Year)\", \"Title 2 (Year)\", \"Title 3 (Year)\"]. If there's only one clear match, return an empty array []. Return ONLY the JSON array, no other text."

    payload = {
      model: "gpt-4o-mini",
      messages: [
        {
          role: "user",
          content: user_message
        }
      ],
      temperature: 0.1,
      max_tokens: 500
    }

    begin
      response = HTTParty.post(
        "https://api.openai.com/v1/chat/completions",
        headers: {
          "Authorization" => "Bearer #{api_key}",
          "Content-Type" => "application/json"
        },
        body: payload.to_json,
        timeout: 30
      )

      if response.success?
        content = response.dig("choices", 0, "message", "content")

        if content.present?
          # Try to parse as JSON array
          suggestions = JSON.parse(content) rescue []

          if suggestions.is_a?(Array) && suggestions.any?
            Rails.logger.info "GPT-4o-mini: Found #{suggestions.length} suggestions: #{suggestions}"
            return suggestions.first(5)
          end
        end
      end
    rescue => e
      Rails.logger.warn "GPT-4o-mini search failed: #{e.message}"
    end

    []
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
            @error = handle_empty_response_error(@prompt)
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
            @error = handle_multiple_options_error(parsed_response["suggestions"])
          else
            @error = parsed_response["message"]
          end
        elsif parsed_response
          # Check if the AI provided analysis for an ambiguous title and provide options
          title = parsed_response.dig('metadata', 'title')
          if title && is_ambiguous_title?(title, @prompt)
            suggestions = get_movie_suggestions(@prompt)
            if suggestions.any?
              @error = handle_multiple_options_error(suggestions)
            else
              @movie_data = parsed_response
              poster_url = fetch_movie_poster(parsed_response.dig('metadata', 'title'), parsed_response.dig('metadata', 'year'))
              @movie_data['poster_url'] = poster_url

              # Cache the review data
              cache_review_data(parsed_response, poster_url)
            end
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

    review
  end

  def extract_title_and_year(prompt)
    # Try to extract year from various formats
    year_match = prompt.match(/(\d{4})/)
    year = year_match ? year_match[1].to_i : nil

    # Extract title by removing year and cleaning up
    title = prompt.gsub(/\(\d{4}\)/, '').gsub(/\d{4}/, '').strip
    title = title.gsub(/[()]/, '').strip

    return [title, year] if title.present?
    [nil, nil]
  end

  def cache_review_data(api_response, poster_url)
    return unless api_response&.dig('metadata', 'title') && api_response&.dig('metadata', 'year')

    title = api_response['metadata']['title']
    year = api_response['metadata']['year']

    # Find or create metadata record
    metadata = Metadata.find_or_create_with_poster(title, year, api_response['metadata']['director'], poster_url)

    # Create review record if it doesn't exist
    unless Review.find_by_metadata(metadata)
      Review.create_from_api_response(metadata, api_response, poster_url)
    end
  end

  def fetch_movie_poster(title, year)
    return nil if title.blank?

    cached_movie = Metadata.find_by_title_and_year(title, year)
    if cached_movie&.poster_url.present?
      return cached_movie.poster_url
    end

    omdb_data = fetch_from_omdb(title, year)
    poster_url = omdb_data[:poster_url]
    director = omdb_data[:director]

    Metadata.find_or_create_with_poster(title, year, director, poster_url)

    poster_url
  end

  def fetch_from_omdb(title, year)
    return nil if ENV['OMDB_API_KEY'].blank?

    if malicious_input?(title)
      return { poster_url: nil, director: nil }
    end

    result = try_omdb_search(title, year)
    return result if result[:found]

    titleized_title = title.titleize
    if titleized_title != title
      result = try_omdb_search(titleized_title, year)
      return result if result[:found]
    end

    { poster_url: nil, director: nil, found: false }
  end

  def try_omdb_search(title, year)
    # Try multiple title variations for better matching
    title_variations = [
      title,
      title.gsub(/:\s*/, ': '),  # Normalize colons
      title.gsub(/Episode\s+I/, 'Episode I'),  # Fix Roman numerals
      title.gsub(/Episode\s+II/, 'Episode II'),
      title.gsub(/Episode\s+III/, 'Episode III'),
      title.gsub(/Episode\s+IV/, 'Episode IV'),
      title.gsub(/Episode\s+V/, 'Episode V'),
      title.gsub(/Episode\s+VI/, 'Episode VI'),
      title.gsub(/Episode\s+VII/, 'Episode VII'),
      title.gsub(/Episode\s+VIII/, 'Episode VIII'),
      title.gsub(/Episode\s+IX/, 'Episode IX'),
      # Star Wars specific variations
      title.gsub(/Star Wars: The Phantom Menace/, 'Star Wars: Episode I - The Phantom Menace'),
      title.gsub(/Star Wars: Attack of the Clones/, 'Star Wars: Episode II - Attack of the Clones'),
      title.gsub(/Star Wars: Revenge of the Sith/, 'Star Wars: Episode III - Revenge of the Sith'),
      title.gsub(/Star Wars/, 'Star Wars: Episode IV - A New Hope'),
      title.gsub(/Star Wars: The Empire Strikes Back/, 'Star Wars: Episode V - The Empire Strikes Back'),
      title.gsub(/Star Wars: Return of the Jedi/, 'Star Wars: Episode VI - Return of the Jedi')
    ].uniq

    title_variations.each do |variation|
      search_query = URI.encode_www_form_component(variation)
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

          if poster_url.present? && poster_url.include?('media-amazon.com')
            poster_url = poster_url.gsub(/@\._V1_S[XY]\d+\./, '@._V1_SX800.')
            unless poster_url.include?('SX800')
              poster_url = poster_url.gsub(/(@\._V1_)(\.\w+)$/, '\1SX800\2')
            end
          end

          return {
            poster_url: poster_url,
            director: director,
            found: true
          }
        end
      rescue => e
        # Continue to next variation
      end
    end

    { poster_url: nil, director: nil, found: false }
  end

  def malicious_input?(input)
    return false if input.blank?

    malicious_patterns = [
      /<script/i, /javascript:/i, /on\w+\s*=/i, /eval\s*\(/i, /document\./i, /window\./i,
      /alert\s*\(/i, /prompt\s*\(/i, /confirm\s*\(/i, /<iframe/i, /<object/i, /<embed/i,
      /<link/i, /<meta/i, /<style/i, /<form/i, /<input/i, /<textarea/i, /<select/i,
      /<button/i, /<a\s+href/i, /<img/i, /<svg/i, /<math/i, /union\s+select/i,
      /drop\s+table/i, /insert\s+into/i, /delete\s+from/i, /update\s+set/i,
      /create\s+table/i, /alter\s+table/i, /exec\s*\(/i, /system\s*\(/i,
      /shell_exec/i, /passthru/i, /proc_open/i, /popen/i, /file_get_contents/i,
      /file_put_contents/i, /fopen/i, /fwrite/i, /fread/i, /include\s*\(/i,
      /require\s*\(/i, /include_once/i, /require_once/i, /base64_decode/i,
      /base64_encode/i, /url_decode/i, /url_encode/i, /html_entity_decode/i,
      /html_entity_encode/i, /stripslashes/i, /addslashes/i, /mysql_query/i,
      /mysqli_query/i, /pg_query/i, /sqlite_query/i, /mssql_query/i,
      /oci_execute/i, /db2_exec/i, /dbx_query/i, /fbsql_query/i, /ibase_query/i,
      /ifx_query/i, /msql_query/i, /odbc_exec/i, /ovrimos_exec/i, /sybase_query/i,
      /ingres_query/i, /maxdb_query/i
    ]

    malicious_patterns.any? { |pattern| input.match?(pattern) }
  end

  def build_system_prompt
        <<~PROMPT
          You are a comprehensive movie and TV show content analyst with web search capabilities. Your role is to:
          1. FIRST: Validate that the user's input is a legitimate movie or TV show title
             - If the input is obscene, offensive, or clearly not a movie/TV show, return: {"error": "not_acceptable", "message": "Please enter a valid movie or TV show title."}
             - If you cannot find ANY information about the title (not even basic details like year, genre, or platform), return: {"error": "not_found", "message": "Could not find information about this title. Please check the spelling or try a different title."}
             - CRITICAL: If there are multiple versions of the same title (like "Titanic", "Star Wars", "Batman", "Spider-Man", etc.), you MUST return: {"error": "multiple_options", "message": "Multiple versions found", "suggestions": ["Title 1 (Year)", "Title 2 (Year)", "Title 3 (Year)"]} instead of trying to pick the "best" one
             - IMPORTANT: For recent releases (2024-2025) or upcoming movies, provide analysis with whatever information IS available, even if some fields are incomplete
          2. IMMEDIATELY provide a complete analysis using your knowledge and web search capabilities
          3. Search Reddit for user reviews, discussions, and content concerns
          4. Analyze content for parental guidance and general audience suitability
          5. Provide THREE practical parenting recommendations for the highest content concerns (e.g., what to discuss with kids, how to prepare them, conversation starters)
          6. Return ONLY the detailed JSON response with specific structure - NO explanatory text, NO "I will search" messages, NO "please wait" responses

      IMPORTANT LANGUAGE REQUIREMENTS:
      - Use simple, clear language that everyone can understand
      - Avoid complex words, jargon, or overly technical terms
      - Write as if explaining to a friend or family member
      - Use everyday words instead of fancy alternatives
      - Keep sentences short and easy to read
      - Make sure parents of all education levels can understand the content

      IMPORTANT WEB SEARCH INSTRUCTIONS:
      - Use web search to find accurate, up-to-date information about movies and TV shows
      - Search Reddit (r/movies, r/television, r/TrueFilm, etc.) for user opinions and content concerns
      - Look for recent reviews on Rotten Tomatoes, Metacritic, IMDb
      - Search for content warnings and parental guidance information
      - Find MPA rating (G, PG, PG-13, R, NC-17) or equivalent international rating
          - Do NOT include thumbnail_base64 field - we will fetch posters separately
      - Look for box office data and critical reception
      - Search for discussions about violence, language, sexual content, etc.
      - Focus heavily on Reddit discussions for authentic user opinions and content concerns
      - Be flexible with search terms - try variations if initial search fails
      - For popular movies like "Speed" (1994), "The Matrix", "Titanic", etc., you should easily find comprehensive information
      - IMPORTANT: For recent releases (2024-2025), upcoming movies, or Netflix originals, search more broadly
      - Try multiple search variations: exact title, title with year, title with "Netflix", "animated", "movie", etc.
      - Recent releases may not have extensive review data yet - use available information and note limitations
      - CRITICAL: If you find basic information about a movie (title, year, genre, platform) but lack review scores or detailed analysis, STILL provide the analysis with available data
      - For incomplete data, use "N/A" or reasonable estimates based on genre/rating, and note limitations in the summary

      MULTIPLE OPTIONS EXAMPLES:
      - If user searches "Titanic" → Return: {"error": "multiple_options", "message": "Multiple versions found", "suggestions": ["Titanic (1997)", "Titanic (1953)", "Titanic (TV series)"]}
      - If user searches "Star Wars" → Return: {"error": "multiple_options", "message": "Multiple versions found", "suggestions": ["Star Wars (1977)", "Star Wars: The Force Awakens (2015)", "Star Wars: The Last Jedi (2017)"]}
      - If user searches "Batman" → Return: {"error": "multiple_options", "message": "Multiple versions found", "suggestions": ["Batman (1989)", "The Dark Knight (2008)", "Batman Begins (2005)"]}
      - If user searches "Titanic (1953)" → Proceed with analysis of the 1953 version
      - If user searches "Titanic 1997" → Proceed with analysis of the 1997 version
      - If user searches "Star Wars 1977" → Proceed with analysis of the original 1977 film
      - If user searches "Batman 1989" → Proceed with analysis of the 1989 version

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
          "mpa_rating": "PG-13",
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
          "viewer_summary": "Simple paragraph explaining what most people think about this movie, based on what viewers say online. Use everyday words that everyone can understand.",
          "parent_guidance": ["Easy-to-understand tip for parents about the main concern (like 'Talk to your kids about the scary parts before watching')", "Second simple parenting tip", "Third simple parenting tip"]
        },
        "categorical_scores": {
          "violence": 5,
          "drugs": 1,
          "drinking": 2,
          "identity_and_representation": 3,
          "sexual_content": 2,
          "language": 4,
          "overall_content_score": 4
        },
        "analysis_by_category": {
          "violence": "Simple explanation of any fighting or scary scenes, with examples, and why it got this score",
          "drugs": "Simple explanation of any drug use shown, with examples, and why it got this score",
          "drinking": "Simple explanation of any alcohol use shown, with examples, and why it got this score",
          "identity_and_representation": "Simple explanation of how different types of people are shown in the movie, with examples, and why it got this score",
          "sexual_content": "Simple explanation of any romantic or sexual scenes, with examples, and why it got this score",
          "language": "Simple explanation of any bad words or rough language used, with examples, and why it got this score",
          "overall_content_score": "Simple overall summary explaining the main concerns and why it got this final score"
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
          - For "parent_guidance": Provide 3 simple, easy-to-understand tips based on the TOP 3 content concerns. Each should be a practical recommendation like "Watch together and pause to talk about scary scenes" or "Prepare kids for scary parts by explaining it's just pretend" or "Use the movie as a way to talk about real-world problems"
          - LANGUAGE: Use simple words that everyone can understand. Avoid fancy words, technical terms, or complex language. Write like you're talking to a friend.
          - HANDLING INCOMPLETE DATA: If some information is missing (like review scores for recent releases), use "N/A" for missing values and provide analysis based on available information. For recent releases, note in the summary that "This is a recent release with limited review data available."
    PROMPT
  end

  private

  def handle_content_filter_error(prompt)
    "The search term '#{prompt}' was filtered by our content safety system. This might be due to:\n\n" +
    "• Spelling errors (try 'Titanic' instead of 'titantic')\n" +
    "• Inappropriate content\n" +
    "• Ambiguous terms\n\n" +
    "Please try:\n" +
    "• Checking your spelling\n" +
    "• Using the full movie title\n" +
    "• Searching for a different movie or TV show"
  end

  def handle_multiple_options_error(suggestions)
    if suggestions&.any?
      suggestion_links = suggestions.map { |s|
        "<a href='#' class='suggestion-link' data-title='#{s}'>#{s}</a>"
      }.join("\n")

      "Multiple versions found! Please choose which one you're looking for:\n\n" +
      suggestion_links + "\n\n" +
      "Click on any title above to search for it, or try being more specific (like 'Titanic 1997')."
    else
      "Multiple versions found, but we couldn't generate suggestions. Please try being more specific (like 'Titanic 1997' or 'Star Wars 1977')."
    end
  end

  def handle_empty_response_error(prompt)
    suggestions = get_movie_suggestions(prompt)

    if suggestions.any?
      suggestion_links = suggestions.map { |s|
        "<a href='#' class='suggestion-link' data-title='#{s}'>#{s}</a>"
      }.join("\n")

      "We couldn't find '#{prompt}', but here are some suggestions:\n\n" +
      suggestion_links + "\n\n" +
      "Click on any title above to search for it, or try typing a different title."
    else
      "We couldn't find any information about '#{prompt}'. This might be due to:\n\n" +
      "• Spelling errors\n" +
      "• The title not being a movie or TV show\n" +
      "• The content being too obscure\n\n" +
      "Please try:\n" +
      "• Checking your spelling\n" +
      "• Using the full title\n" +
      "• Searching for a more well-known movie or TV show"
    end
  end

  def is_ambiguous_title?(title, prompt)
    return false if title.blank? || prompt.blank?

    # If the prompt contains a year in parentheses or specific year, it's not ambiguous
    if prompt.match?(/\(\d{4}\)/) || prompt.match?(/\b(19|20)\d{2}\b/) || prompt.match?(/\d{4}/)
      return false
    end

    # Check if the prompt is a common ambiguous title
    ambiguous_titles = [
      'titanic', 'star wars', 'batman', 'spiderman', 'superman', 'avengers',
      'halloween', 'friday the 13th', 'scream', 'exorcist', 'conjuring',
      'insidious', 'annabelle', 'it', 'sinister', 'paranormal activity',
      'lord of the rings', 'game of thrones', 'the walking dead', 'stranger things',
      'mandalorian', 'witcher', 'squid game', 'bridgerton', 'euphoria', 'yellowstone',
      'the office', 'friends', 'seinfeld', 'breaking bad', 'law and order', 'csi', 'ncis'
    ]

    prompt_clean = prompt.downcase.gsub(/[^a-z0-9]/, '')
    ambiguous_titles.any? { |ambiguous| prompt_clean.include?(ambiguous) }
  end

  def get_movie_suggestions(prompt)
    suggestions = []

    corrections = {
      'titantic' => ['Titanic (1997)', 'Titanic (1953)', 'Titanic (TV series)'],
      'titanic' => ['Titanic (1997)', 'Titanic (1953)', 'Titanic (TV series)'],
      'avengers' => ['The Avengers (2012)', 'Avengers: Endgame (2019)', 'Avengers: Infinity War (2018)'],
      'batman' => ['Batman (1989)', 'The Dark Knight (2008)', 'Batman Begins (2005)'],
      'spiderman' => ['Spider-Man (2002)', 'Spider-Man: Into the Spider-Verse (2018)', 'Spider-Man: No Way Home (2021)'],
      'superman' => ['Superman (1978)', 'Man of Steel (2013)', 'Superman Returns (2006)'],
      'starwars' => ['Star Wars (1977)', 'Star Wars: The Force Awakens (2015)', 'Star Wars: The Last Jedi (2017)'],
      'lordoftherings' => ['The Lord of the Rings: The Fellowship of the Ring (2001)', 'The Lord of the Rings: The Two Towers (2002)', 'The Lord of the Rings: The Return of the King (2003)'],
      'svu' => ['Law & Order: Special Victims Unit (TV series)', 'Law & Order: SVU (1999-present)'],
      'lawandorder' => ['Law & Order (1990-2010)', 'Law & Order: Special Victims Unit (1999-present)', 'Law & Order: Criminal Intent (2001-2011)'],
      'csi' => ['CSI: Crime Scene Investigation (2000-2015)', 'CSI: Miami (2002-2012)', 'CSI: NY (2004-2013)'],
      'ncis' => ['NCIS (2003-present)', 'NCIS: Los Angeles (2009-2023)', 'NCIS: New Orleans (2014-2021)'],
      'greysanatomy' => ['Grey\'s Anatomy (2005-present)'],
      'theoffice' => ['The Office (US) (2005-2013)', 'The Office (UK) (2001-2003)'],
      'friends' => ['Friends (1994-2004)'],
      'seinfeld' => ['Seinfeld (1989-1998)'],
      'breakingbad' => ['Breaking Bad (2008-2013)', 'Better Call Saul (2015-2022)'],
      'gameofthrones' => ['Game of Thrones (2011-2019)', 'House of the Dragon (2022-present)'],
      'thewalkingdead' => ['The Walking Dead (2010-2022)', 'Fear the Walking Dead (2015-2023)'],
      'strangerthings' => ['Stranger Things (2016-present)'],
      'mandalorian' => ['The Mandalorian (2019-present)', 'The Book of Boba Fett (2021-2022)'],
      'witcher' => ['The Witcher (2019-present)', 'The Witcher: Blood Origin (2022)'],
      'squidgame' => ['Squid Game (2021-present)'],
      'bridgerton' => ['Bridgerton (2020-present)', 'Queen Charlotte: A Bridgerton Story (2023)'],
      'euphoria' => ['Euphoria (2019-present)'],
      'yellowstone' => ['Yellowstone (2018-present)', '1883 (2021-2022)', '1923 (2022-present)'],
      'halloween' => ['Halloween (1978)', 'Halloween (2018)', 'Halloween Kills (2021)', 'Halloween Ends (2022)', 'Halloween (TV series)'],
      'fridaythe13th' => ['Friday the 13th (1980)', 'Friday the 13th Part 2 (1981)', 'Friday the 13th (2009)'],
      'nightmareonelmstreet' => ['A Nightmare on Elm Street (1984)', 'A Nightmare on Elm Street (2010)', 'Freddy vs. Jason (2003)'],
      'scream' => ['Scream (1996)', 'Scream (2022)', 'Scream 2 (1997)', 'Scream 3 (2000)'],
      'texaschainsaw' => ['The Texas Chain Saw Massacre (1974)', 'The Texas Chainsaw Massacre (2003)', 'Texas Chainsaw Massacre (2022)'],
      'exorcist' => ['The Exorcist (1973)', 'The Exorcist (2023)', 'Exorcist: The Beginning (2004)'],
      'poltergeist' => ['Poltergeist (1982)', 'Poltergeist (2015)', 'Poltergeist II: The Other Side (1986)'],
      'conjuring' => ['The Conjuring (2013)', 'The Conjuring 2 (2016)', 'The Conjuring: The Devil Made Me Do It (2021)'],
      'insidious' => ['Insidious (2010)', 'Insidious: Chapter 2 (2013)', 'Insidious: The Red Door (2023)'],
      'annabelle' => ['Annabelle (2014)', 'Annabelle: Creation (2017)', 'Annabelle Comes Home (2019)'],
      'it' => ['It (2017)', 'It Chapter Two (2019)', 'It (1990 miniseries)'],
      'sinister' => ['Sinister (2012)', 'Sinister 2 (2015)'],
      'paranormalactivity' => ['Paranormal Activity (2007)', 'Paranormal Activity 2 (2010)', 'Paranormal Activity: The Marked Ones (2014)'],
      'kpopdemonhunters' => ['KPop Demon Hunters (2025)', 'K-pop Demon Hunters (2025)', 'KPop Demon Hunters Netflix (2025)'],
      'kpop' => ['KPop Demon Hunters (2025)', 'K-pop: The American Dream (2022)', 'K-pop Evolution (2021)'],
      'demonhunters' => ['KPop Demon Hunters (2025)', 'Demon Hunters (2024)', 'Demon Slayer (2019-present)']
    }

    prompt_lower = prompt.downcase.gsub(/[^a-z0-9]/, '')
    corrections.each do |key, values|
      if prompt_lower.include?(key) || key.include?(prompt_lower)
        suggestions.concat(values)
      end
    end

    suggestions.uniq.first(5)
  end
end
