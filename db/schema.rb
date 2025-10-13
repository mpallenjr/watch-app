# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.0].define(version: 2025_01_10_000004) do
  create_table "metadata", force: :cascade do |t|
    t.string "title", null: false
    t.integer "year", null: false
    t.string "director"
    t.string "poster_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["title", "year"], name: "index_metadata_on_title_and_year", unique: true
    t.index ["title"], name: "index_metadata_on_title"
    t.index ["year"], name: "index_metadata_on_year"
  end

  create_table "reviews", force: :cascade do |t|
    t.integer "metadata_id", null: false
    t.text "metadata_json", null: false
    t.text "aggregated_review_json", null: false
    t.text "review_json", null: false
    t.text "categorical_scores_json", null: false
    t.text "analysis_by_category_json", null: false
    t.string "poster_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["metadata_id", "created_at"], name: "index_reviews_on_metadata_id_and_created_at"
    t.index ["metadata_id"], name: "index_reviews_on_metadata_id"
  end

  add_foreign_key "reviews", "metadata", column: "metadata_id"
end
