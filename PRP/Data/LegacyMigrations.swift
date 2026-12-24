import Foundation
// Migrations 5 (body) and 6 (exchange) were defined next to repositories that the Health v3 model replaced.
// They are kept byte-for-byte: their checksums are recorded in every existing database.
extension Migration {
    static let body=Migration(version:5,statements:["CREATE TABLE body_weight_entries(profile_id TEXT NOT NULL REFERENCES profiles(id),local_date TEXT NOT NULL,timezone TEXT NOT NULL,weight_mg INTEGER NOT NULL CHECK(weight_mg BETWEEN 20000000 AND 300000000),source TEXT NOT NULL,created_at INTEGER NOT NULL,updated_at INTEGER NOT NULL,PRIMARY KEY(profile_id,local_date))"])
}
extension Migration {
    static let exchange=Migration(version:6,statements:["CREATE TABLE import_jobs(id TEXT PRIMARY KEY,type TEXT NOT NULL,hash TEXT NOT NULL,result TEXT NOT NULL,created_at INTEGER NOT NULL)","CREATE TABLE export_jobs(id TEXT PRIMARY KEY,type TEXT NOT NULL,hash TEXT NOT NULL,created_at INTEGER NOT NULL)"])
}

// Health v3 (version 10). Kept for the migration chain; its health_records table is no longer read —
// Health data now lives in health.sqlite (Packages/PRPHealth).
extension Migration {
    /// Health v3 (spec prp_health v3, local schema): one record per entity, JSON payload in spec shape.
    /// Body weights move over; the Plan V2 training/diet tables are retired (a pre-migration snapshot is
    /// written by Migration.run before this runs on an existing database).
    static let healthV3 = Migration(version: 10, statements: [
        "CREATE TABLE health_records(kind TEXT NOT NULL CHECK(length(kind) BETWEEN 1 AND 40),id TEXT NOT NULL CHECK(length(id) BETWEEN 1 AND 200),date TEXT,payload TEXT NOT NULL CHECK(json_valid(payload)),PRIMARY KEY(kind,id))",
        "CREATE INDEX health_records_by_date ON health_records(kind,date)",
        "INSERT INTO health_records(kind,id,date,payload) SELECT 'weight',local_date,local_date,json_object('date',local_date,'kg',round(weight_mg/1000000.0,3),'source',source) FROM body_weight_entries",
        "INSERT OR IGNORE INTO health_records(kind,id,date,payload) SELECT 'meta','unit',NULL,json_quote(value) FROM app_settings WHERE key='unit' AND value IN ('kg','lb') LIMIT 1",
        "DROP TRIGGER IF EXISTS immutable_plan_versions", "DROP TRIGGER IF EXISTS immutable_intake_items", "DROP TRIGGER IF EXISTS nonnegative_stock",
        "DROP TRIGGER IF EXISTS immutable_ledger", "DROP TRIGGER IF EXISTS immutable_v2_prescription", "DROP TRIGGER IF EXISTS v2_active_guard",
        "DROP TRIGGER IF EXISTS v2_resume_guard", "DROP TRIGGER IF EXISTS legacy_active_guard", "DROP TRIGGER IF EXISTS legacy_resume_guard",
        "DROP TRIGGER IF EXISTS immutable_session_exercises"
    ] + ["inventory_movements", "operations", "intake_items", "meal_intakes", "meal_draft_items", "daily_meal_choices_v2", "daily_meals",
         "daily_nutrition_targets", "daily_meal_templates_v2", "meal_template_items", "meal_templates", "prep_batches", "shopping_items",
         "session_runs_v2", "scheduled_sessions_v2", "training_days_v2",
         "workout_sets", "session_exercises", "session_segments", "workout_sessions", "scheduled_workouts",
         "workout_target_sets", "workout_template_exercises", "workout_templates",
         "plan_versions", "plans", "foods", "exercises", "import_jobs", "export_jobs", "exercise_library", "saved_meals", "body_weight_entries"
        ].map { "DROP TABLE IF EXISTS \($0)" })
}
