class CreateRepositories < ActiveRecord::Migration[8.1]
  def change
    create_table :repositories do |t|
      t.bigint   :github_id, null: false
      t.string   :name
      t.string   :full_name
      t.string   :url
      t.jsonb    :last_payload
      t.datetime :last_enriched_at
      t.timestamps
    end
    add_index :repositories, :github_id, unique: true
  end
end
