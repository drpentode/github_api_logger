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

ActiveRecord::Schema[8.1].define(version: 2026_05_03_000006) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "actors", force: :cascade do |t|
    t.string "avatar_url"
    t.datetime "created_at", null: false
    t.string "display_login"
    t.bigint "github_id", null: false
    t.datetime "last_enriched_at"
    t.string "login"
    t.datetime "updated_at", null: false
    t.index ["github_id"], name: "index_actors_on_github_id", unique: true
  end

  create_table "poll_states", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "last_etag"
    t.datetime "last_polled_at"
    t.string "last_seen_event_id"
    t.string "name", null: false
    t.integer "rate_remaining"
    t.datetime "rate_reset_at"
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_poll_states_on_name", unique: true
  end

  create_table "push_events", force: :cascade do |t|
    t.bigint "actor_github_id"
    t.string "before_sha", null: false
    t.datetime "created_at", null: false
    t.string "github_event_id", null: false
    t.string "head_sha", null: false
    t.datetime "occurred_at", null: false
    t.bigint "push_id", null: false
    t.bigint "raw_event_id", null: false
    t.string "ref", null: false
    t.bigint "repo_github_id", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_github_id"], name: "index_push_events_on_actor_github_id"
    t.index ["github_event_id"], name: "index_push_events_on_github_event_id", unique: true
    t.index ["occurred_at"], name: "index_push_events_on_occurred_at"
    t.index ["raw_event_id"], name: "index_push_events_on_raw_event_id"
    t.index ["repo_github_id"], name: "index_push_events_on_repo_github_id"
  end

  create_table "raw_events", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "etag"
    t.string "event_type", null: false
    t.datetime "fetched_at", null: false
    t.string "github_event_id", null: false
    t.jsonb "payload", null: false
    t.datetime "updated_at", null: false
    t.index ["event_type"], name: "index_raw_events_on_event_type"
    t.index ["fetched_at"], name: "index_raw_events_on_fetched_at"
    t.index ["github_event_id"], name: "index_raw_events_on_github_event_id", unique: true
  end

  create_table "repositories", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "full_name"
    t.bigint "github_id", null: false
    t.datetime "last_enriched_at"
    t.jsonb "last_payload"
    t.string "name"
    t.datetime "updated_at", null: false
    t.string "url"
    t.index ["github_id"], name: "index_repositories_on_github_id", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "push_events", "raw_events"
end
