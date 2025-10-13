class CreateReviews < ActiveRecord::Migration[8.0]
  def change
    create_table :reviews, if_not_exists: true do |t|
      t.references :metadata, null: false, foreign_key: true
      t.text :metadata_json, null: false
      t.text :aggregated_review_json, null: false
      t.text :review_json, null: false
      t.text :categorical_scores_json, null: false
      t.text :analysis_by_category_json, null: false
      t.string :poster_url
      t.datetime :created_at, null: false
      t.datetime :updated_at, null: false

      t.index [:metadata_id], name: "index_reviews_on_metadata_id"
    end
  end
end
