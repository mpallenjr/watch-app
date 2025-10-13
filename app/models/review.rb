class Review < ApplicationRecord
  belongs_to :metadata

  validates :metadata_json, presence: true
  validates :aggregated_review_json, presence: true
  validates :review_json, presence: true
  validates :categorical_scores_json, presence: true
  validates :analysis_by_category_json, presence: true

  # Parse JSON fields for easy access
  def metadata_data
    @metadata_data ||= JSON.parse(metadata_json) rescue {}
  end

  def aggregated_review_data
    @aggregated_review_data ||= JSON.parse(aggregated_review_json) rescue {}
  end

  def review_data
    @review_data ||= JSON.parse(review_json) rescue {}
  end

  def categorical_scores_data
    @categorical_scores_data ||= JSON.parse(categorical_scores_json) rescue {}
  end

  def analysis_by_category_data
    @analysis_by_category_data ||= JSON.parse(analysis_by_category_json) rescue {}
  end

  # Create a complete review data structure
  def complete_review_data
    {
      "metadata" => metadata_data,
      "aggregated_review" => aggregated_review_data,
      "review" => review_data,
      "categorical_scores" => categorical_scores_data,
      "analysis_by_category" => analysis_by_category_data,
      "poster_url" => poster_url
    }
  end

  # Find existing review for a metadata record
  def self.find_by_metadata(metadata)
    where(metadata_id: metadata.id).first
  end

  # Create review from API response data
  def self.create_from_api_response(metadata, api_response, poster_url = nil)
    create(
      metadata_id: metadata.id,
      metadata_json: api_response['metadata'].to_json,
      aggregated_review_json: api_response['aggregated_review'].to_json,
      review_json: api_response['review'].to_json,
      categorical_scores_json: api_response['categorical_scores'].to_json,
      analysis_by_category_json: api_response['analysis_by_category'].to_json,
      poster_url: poster_url
    )
  end
end
