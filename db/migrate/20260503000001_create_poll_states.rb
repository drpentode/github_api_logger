class CreatePollStates < ActiveRecord::Migration[8.1]
  def change
    create_table :poll_states do |t|
      t.string   :name, null: false
      t.string   :last_etag
      t.string   :last_seen_event_id
      t.integer  :rate_remaining
      t.datetime :rate_reset_at
      t.datetime :last_polled_at
      t.timestamps
    end
    add_index :poll_states, :name, unique: true
  end
end
