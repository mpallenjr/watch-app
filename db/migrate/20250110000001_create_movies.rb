class CreateMovies < ActiveRecord::Migration[7.1]
  def change
    create_table :movies do |t|
      t.string :title, null: false
      t.integer :year, null: false
      t.string :director
      t.string :poster_url
      t.timestamps
    end

    add_index :movies, [:title, :year], unique: true
    add_index :movies, :title
    add_index :movies, :year
  end
end
