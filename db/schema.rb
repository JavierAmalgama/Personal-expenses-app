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

ActiveRecord::Schema[7.1].define(version: 2026_12_10_120100) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "plpgsql"

  # Custom types defined in this database.
  # Note that some types may not work with other database engines. Be careful if changing database.
  create_enum "credit_card_brand", ["visa", "amex", "mercado_pago", "other"]
  create_enum "currency", ["ARS", "USD"]
  create_enum "movement_kind", ["income", "expense"]
  create_enum "payment_method", ["cash", "debit_card", "credit_card", "transfer", "other"]

  create_table "categories", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "parent_id"
    t.string "name", null: false
    t.enum "kind", null: false, enum_type: "movement_kind"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["parent_id"], name: "index_categories_on_parent_id"
    t.index ["user_id", "parent_id", "name"], name: "index_categories_on_user_id_and_parent_id_and_name", unique: true, nulls_not_distinct: true
    t.index ["user_id"], name: "index_categories_on_user_id"
  end

  create_table "events", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_events_on_user_id"
  end

  create_table "identities", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "provider", null: false
    t.string "uid", null: false
    t.string "email"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["provider", "uid"], name: "index_identities_on_provider_and_uid", unique: true
    t.index ["user_id", "provider"], name: "index_identities_on_user_id_and_provider", unique: true
  end

  create_table "monthly_stats", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.date "month", null: false
    t.enum "currency", null: false, enum_type: "currency"
    t.decimal "expenses_total", precision: 12, scale: 2, default: "0.0", null: false
    t.decimal "reimbursed_total", precision: 12, scale: 2, default: "0.0", null: false
    t.decimal "income_total", precision: 12, scale: 2, default: "0.0", null: false
    t.integer "movements_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "month", "currency"], name: "index_monthly_stats_on_user_id_and_month_and_currency", unique: true
  end

  create_table "monthly_summaries", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.date "month", null: false
    t.enum "currency", null: false, enum_type: "currency"
    t.decimal "budget", precision: 12, scale: 2, null: false
    t.decimal "spent_total", precision: 12, scale: 2
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "month"], name: "index_monthly_summaries_on_user_id_and_month", unique: true
  end

  create_table "movements", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.date "date", null: false
    t.string "description", null: false
    t.decimal "amount", precision: 12, scale: 2, null: false
    t.enum "currency", default: "ARS", null: false, enum_type: "currency"
    t.enum "payment_method", enum_type: "payment_method"
    t.enum "credit_card", enum_type: "credit_card_brand"
    t.string "beneficiary"
    t.text "notes"
    t.boolean "shared", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "category_id"
    t.bigint "event_id"
    t.jsonb "offset_data"
    t.string "type", null: false
    t.decimal "reimbursed_amount", precision: 12, scale: 2, default: "0.0", null: false
    t.index ["category_id"], name: "index_movements_on_category_id"
    t.index ["event_id"], name: "index_movements_on_event_id"
    t.index ["offset_data"], name: "index_movements_on_offset_data", opclass: :jsonb_path_ops, using: :gin
    t.index ["user_id", "date"], name: "index_movements_on_user_id_and_date"
    t.index ["user_id", "type"], name: "index_movements_on_user_id_and_type"
  end

  create_table "oauth_handoff_codes", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token_digest", null: false
    t.string "challenge", null: false
    t.datetime "expires_at", null: false
    t.datetime "used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token_digest"], name: "index_oauth_handoff_codes_on_token_digest", unique: true
    t.index ["user_id"], name: "index_oauth_handoff_codes_on_user_id"
  end

  create_table "refresh_tokens", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "revoked_at"
    t.index ["token_digest"], name: "index_refresh_tokens_on_token_digest", unique: true
    t.index ["user_id"], name: "index_refresh_tokens_on_user_id"
  end

  create_table "user_settings", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.decimal "monthly_budget", precision: 12, scale: 2
    t.enum "budget_currency", default: "ARS", null: false, enum_type: "currency"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_user_settings_on_user_id", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "name", null: false
    t.string "email", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "password_digest"
    t.index ["email"], name: "index_users_on_email", unique: true
  end

  add_foreign_key "categories", "categories", column: "parent_id", on_delete: :cascade
  add_foreign_key "categories", "users", on_delete: :cascade
  add_foreign_key "events", "users", on_delete: :cascade
  add_foreign_key "identities", "users", on_delete: :cascade
  add_foreign_key "monthly_stats", "users", on_delete: :cascade
  add_foreign_key "monthly_summaries", "users", on_delete: :cascade
  add_foreign_key "movements", "categories", on_delete: :nullify
  add_foreign_key "movements", "events", on_delete: :nullify
  add_foreign_key "movements", "users", on_delete: :cascade
  add_foreign_key "oauth_handoff_codes", "users", on_delete: :cascade
  add_foreign_key "refresh_tokens", "users", on_delete: :cascade
  add_foreign_key "user_settings", "users", on_delete: :cascade
end
