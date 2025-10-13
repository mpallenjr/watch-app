class SetupDatabaseStructure < ActiveRecord::Migration[8.0]
  def up
    # Create schema_migrations table if it doesn't exist
    unless table_exists?(:schema_migrations)
      create_table :schema_migrations, id: false do |t|
        t.string :version, null: false
      end
      add_index :schema_migrations, :version, unique: true
    end

    # Rename movies table to metadata if it exists
    if table_exists?(:movies) && !table_exists?(:metadata)
      rename_table :movies, :metadata
    end

    # Create reviews table if it doesn't exist
    unless table_exists?(:reviews)
      create_table :reviews do |t|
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

    # Mark migrations as run
    execute "INSERT OR IGNORE INTO schema_migrations (version) VALUES ('20250110000001')"
    execute "INSERT OR IGNORE INTO schema_migrations (version) VALUES ('20250110000002')"
    execute "INSERT OR IGNORE INTO schema_migrations (version) VALUES ('20250110000003')"
  end

  def down
    # This is a complex migration, so we'll leave the down method empty
    # If rollback is needed, it should be done manually
  end
end
