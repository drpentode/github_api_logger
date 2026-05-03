class CreateRawEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :raw_events do |t|
      t.string   :github_event_id, null: false
      t.string   :event_type, null: false
      t.jsonb    :payload, null: false
      t.string   :etag
      t.datetime :fetched_at, null: false
      t.timestamps
    end
    add_index :raw_events, :github_event_id, unique: true
    add_index :raw_events, :event_type
    add_index :raw_events, :fetched_at
  end
end
