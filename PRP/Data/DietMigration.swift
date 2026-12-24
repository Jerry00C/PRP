import Foundation
extension Migration {
    static let diet = Migration(version:4,statements:[
        "CREATE TABLE meal_templates(id TEXT PRIMARY KEY,version_id TEXT NOT NULL REFERENCES plan_versions(id),slot_id TEXT NOT NULL,title TEXT NOT NULL,time TEXT NOT NULL,UNIQUE(version_id,slot_id))",
        "CREATE TABLE meal_template_items(id TEXT PRIMARY KEY,template_id TEXT NOT NULL REFERENCES meal_templates(id),food_id TEXT NOT NULL REFERENCES foods(id),position INTEGER NOT NULL,payload TEXT NOT NULL,UNIQUE(template_id,position))",
        "CREATE TABLE daily_nutrition_targets(profile_id TEXT NOT NULL REFERENCES profiles(id),local_date TEXT NOT NULL,nutrition TEXT NOT NULL,version_id TEXT REFERENCES plan_versions(id),PRIMARY KEY(profile_id,local_date))",
        "CREATE TABLE daily_meals(id TEXT PRIMARY KEY,profile_id TEXT NOT NULL REFERENCES profiles(id),local_date TEXT NOT NULL,slot_id TEXT NOT NULL,title TEXT NOT NULL,time TEXT NOT NULL,version_id TEXT REFERENCES plan_versions(id),draft_revision INTEGER NOT NULL DEFAULT 1,user_edited INTEGER NOT NULL DEFAULT 0 CHECK(user_edited IN (0,1)),UNIQUE(profile_id,local_date,slot_id))",
        "CREATE TABLE meal_draft_items(id TEXT PRIMARY KEY,daily_meal_id TEXT NOT NULL REFERENCES daily_meals(id),food_id TEXT NOT NULL REFERENCES foods(id),position INTEGER NOT NULL,payload TEXT NOT NULL,UNIQUE(daily_meal_id,position))",
        "CREATE TABLE meal_intakes(id TEXT PRIMARY KEY,daily_meal_id TEXT NOT NULL REFERENCES daily_meals(id),revision INTEGER NOT NULL,status TEXT NOT NULL CHECK(status IN ('active','superseded','undone')),created_at INTEGER NOT NULL,UNIQUE(daily_meal_id,revision))",
        "CREATE UNIQUE INDEX one_active_intake ON meal_intakes(daily_meal_id) WHERE status='active'",
        "CREATE TABLE intake_items(id TEXT PRIMARY KEY,intake_id TEXT NOT NULL REFERENCES meal_intakes(id),food_id TEXT NOT NULL REFERENCES foods(id),position INTEGER NOT NULL,payload TEXT NOT NULL,nutrition TEXT NOT NULL,UNIQUE(intake_id,position))",
        "CREATE TRIGGER immutable_intake_items BEFORE UPDATE ON intake_items BEGIN SELECT RAISE(ABORT,'Intake snapshots are immutable'); END",
        "CREATE TABLE prep_batches(id TEXT PRIMARY KEY,profile_id TEXT NOT NULL REFERENCES profiles(id),food_id TEXT NOT NULL REFERENCES foods(id),completed_date TEXT NOT NULL,yield_milli INTEGER NOT NULL CHECK(yield_milli>0),unit TEXT NOT NULL CHECK(unit IN ('g','ml','piece')),food_snapshot TEXT NOT NULL,recipe TEXT NOT NULL,expiry_date TEXT,storage TEXT NOT NULL,created_at INTEGER NOT NULL)",
        "CREATE TABLE operations(id TEXT PRIMARY KEY,kind TEXT NOT NULL,request TEXT NOT NULL,created_at INTEGER NOT NULL)",
        "CREATE TABLE inventory_movements(id TEXT PRIMARY KEY,batch_id TEXT NOT NULL REFERENCES prep_batches(id),signed_quantity INTEGER NOT NULL CHECK(signed_quantity!=0),reason TEXT NOT NULL,intake_item_id TEXT REFERENCES intake_items(id),operation_id TEXT NOT NULL REFERENCES operations(id),reverses_id TEXT UNIQUE REFERENCES inventory_movements(id),created_at INTEGER NOT NULL)",
        "CREATE INDEX batch_ledger ON inventory_movements(batch_id)",
        "CREATE TRIGGER nonnegative_stock BEFORE INSERT ON inventory_movements WHEN NEW.signed_quantity+(SELECT COALESCE(SUM(signed_quantity),0) FROM inventory_movements WHERE batch_id=NEW.batch_id)<0 BEGIN SELECT RAISE(ABORT,'Insufficient stock'); END",
        "CREATE TRIGGER immutable_ledger BEFORE UPDATE ON inventory_movements BEGIN SELECT RAISE(ABORT,'Ledger is immutable'); END",
        "CREATE TABLE shopping_items(id TEXT PRIMARY KEY,profile_id TEXT NOT NULL REFERENCES profiles(id),food_id TEXT REFERENCES foods(id),name TEXT NOT NULL,quantity_milli INTEGER NOT NULL CHECK(quantity_milli>=0),unit TEXT NOT NULL CHECK(unit IN ('g','ml','piece')),checked INTEGER NOT NULL DEFAULT 0 CHECK(checked IN (0,1)),manual INTEGER NOT NULL DEFAULT 1 CHECK(manual IN (0,1)))"
    ])
}
