import Foundation
extension Migration {
    static let planV2=Migration(version:7,statements:[
        "DROP INDEX one_unfinished_session",
        "CREATE UNIQUE INDEX one_active_legacy_session ON workout_sessions(profile_id) WHERE status='active'",
        "CREATE TABLE training_days_v2(profile_id TEXT NOT NULL REFERENCES profiles(id),local_date TEXT NOT NULL,version_id TEXT NOT NULL REFERENCES plan_versions(id),PRIMARY KEY(profile_id,local_date))",
        "CREATE TABLE scheduled_sessions_v2(id TEXT PRIMARY KEY,profile_id TEXT NOT NULL REFERENCES profiles(id),local_date TEXT NOT NULL,session_key TEXT NOT NULL,position INTEGER NOT NULL,version_id TEXT NOT NULL REFERENCES plan_versions(id),prescription TEXT NOT NULL,UNIQUE(profile_id,local_date,session_key))",
        "CREATE TABLE session_runs_v2(id TEXT PRIMARY KEY,scheduled_id TEXT NOT NULL UNIQUE REFERENCES scheduled_sessions_v2(id),profile_id TEXT NOT NULL REFERENCES profiles(id),local_date TEXT NOT NULL,timezone TEXT NOT NULL,prescription TEXT NOT NULL,status TEXT NOT NULL CHECK(status IN ('active','suspended','finished')),started_at INTEGER NOT NULL,finished_at INTEGER,elapsed_ms INTEGER NOT NULL DEFAULT 0 CHECK(elapsed_ms>=0),running_since INTEGER,current_index INTEGER NOT NULL DEFAULT 0 CHECK(current_index>=0),rest_until INTEGER,actual TEXT NOT NULL,CHECK((status='active')=(running_since IS NOT NULL)))",
        "CREATE UNIQUE INDEX one_active_v2_session ON session_runs_v2(profile_id) WHERE status='active'",
        "CREATE TRIGGER immutable_v2_prescription BEFORE UPDATE OF prescription,scheduled_id,profile_id,local_date,timezone,started_at ON session_runs_v2 BEGIN SELECT RAISE(ABORT,'Session snapshot is immutable'); END",
        "CREATE TRIGGER v2_active_guard BEFORE INSERT ON session_runs_v2 WHEN NEW.status='active' AND EXISTS(SELECT 1 FROM workout_sessions WHERE profile_id=NEW.profile_id AND status='active') BEGIN SELECT RAISE(ABORT,'Another session is active'); END",
        "CREATE TRIGGER v2_resume_guard BEFORE UPDATE OF status ON session_runs_v2 WHEN NEW.status='active' AND EXISTS(SELECT 1 FROM workout_sessions WHERE profile_id=NEW.profile_id AND status='active') BEGIN SELECT RAISE(ABORT,'Another session is active'); END",
        "CREATE TRIGGER legacy_active_guard BEFORE INSERT ON workout_sessions WHEN NEW.status='active' AND EXISTS(SELECT 1 FROM session_runs_v2 WHERE profile_id=NEW.profile_id AND status='active') BEGIN SELECT RAISE(ABORT,'Another session is active'); END",
        "CREATE TRIGGER legacy_resume_guard BEFORE UPDATE OF status ON workout_sessions WHEN NEW.status='active' AND EXISTS(SELECT 1 FROM session_runs_v2 WHERE profile_id=NEW.profile_id AND status='active') BEGIN SELECT RAISE(ABORT,'Another session is active'); END",
        "CREATE TABLE daily_meal_choices_v2(meal_id TEXT PRIMARY KEY REFERENCES daily_meals(id),options TEXT NOT NULL,selected_id TEXT)",
        "CREATE TABLE daily_meal_templates_v2(id TEXT PRIMARY KEY,version_id TEXT NOT NULL REFERENCES plan_versions(id),local_date TEXT NOT NULL,slot_id TEXT NOT NULL,payload TEXT NOT NULL,UNIQUE(version_id,local_date,slot_id))"
    ])
}
extension Migration {
    /// Additive: how the session felt, chosen on Finish (run: easy/steady/hard, yoga: loose/steady/tight).
    static let sessionFeel=Migration(version:8,statements:[
        "ALTER TABLE session_runs_v2 ADD COLUMN feel TEXT CHECK(feel IS NULL OR feel IN ('easy','steady','hard','loose','tight'))"
    ])
}
extension Migration {
    /// Mine (UI mock 2026-11-20): exercise library with an optional video field (default none),
    /// saved meals, and the origin of each food (imported plan or user-created).
    static let mine=Migration(version:9,statements:[
        "CREATE TABLE exercise_library(id TEXT PRIMARY KEY,profile_id TEXT NOT NULL REFERENCES profiles(id),name TEXT NOT NULL CHECK(length(name) BETWEEN 1 AND 100),kind TEXT NOT NULL CHECK(kind IN ('strength','yoga','run','meditation')),muscle TEXT NOT NULL DEFAULT '' CHECK(length(muscle)<=60),cue TEXT NOT NULL DEFAULT '' CHECK(length(cue)<=200),video TEXT,exercise_id TEXT,origin TEXT NOT NULL CHECK(origin IN ('plan','user')),archived INTEGER NOT NULL DEFAULT 0 CHECK(archived IN (0,1)),created_at INTEGER NOT NULL,updated_at INTEGER NOT NULL,UNIQUE(profile_id,kind,name))",
        "CREATE TABLE saved_meals(id TEXT PRIMARY KEY,profile_id TEXT NOT NULL REFERENCES profiles(id),name TEXT NOT NULL CHECK(length(name) BETWEEN 1 AND 100),items TEXT NOT NULL,position INTEGER NOT NULL,created_at INTEGER NOT NULL,updated_at INTEGER NOT NULL)",
        "ALTER TABLE foods ADD COLUMN origin TEXT NOT NULL DEFAULT 'plan' CHECK(origin IN ('plan','user'))"
    ])
}
