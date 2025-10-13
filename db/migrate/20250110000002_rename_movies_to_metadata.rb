class RenameMoviesToMetadata < ActiveRecord::Migration[8.0]
  def change
    rename_table :movies, :metadata
  end
end
