class CreatePushEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :push_events do |t|
      t.references :raw_event, null: false, foreign_key: true
      t.string  :github_event_id, null: false
      t.bigint  :repo_github_id,  null: false
      t.bigint  :push_id,         null: false
      t.string  :ref,             null: false
      t.string  :head_sha,        null: false
      t.string  :before_sha,      null: false
      t.bigint  :actor_github_id
      t.datetime :occurred_at,    null: false
      t.timestamps
    end
    add_index :push_events, :github_event_id, unique: true
    add_index :push_events, :repo_github_id
    add_index :push_events, :actor_github_id
    add_index :push_events, :occurred_at
  end
end
