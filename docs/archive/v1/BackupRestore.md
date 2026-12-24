# Backup, restore and recovery

Home → Health tile → Export → **Export full backup** writes a `prp_backup` JSON through Files. Store it outside the app container before app updates or device changes. Internal SQLite snapshots are not a substitute: uninstalling the app may remove them.

The backup contains all business tables, including catalog/reference snapshots, plan revisions, drafts, actual training/intake, body weight, mood, settings, prep recipes and inventory operation/ledger history. It excludes Keychain PIN verification material. Keep exported health and diet data in a location you control. V1 does not encrypt exported JSON.

To restore: **Choose backup to restore**, review record counts, then **Replace local data** and confirm **Restore backup**. The existing PIN remains unchanged. A backup is not a plan and cannot be applied by the plan importer.

Validation takes place in a separate staging database. It checks file/schema versions, size (50 MB), SHA-256 content checksum, exact table/column sets, SQL constraints, foreign keys, dates, timing state, immutable snapshots, inventory totals/reversals, intake allocations and plan revision state. Supported older schemas migrate in staging before replacement. Future schemas are refused.

Replacement creates a consistent SQLite Backup API snapshot of the live database, writes an interruption marker, closes handles, atomically replaces the main file, reopens and validates it. Failure restores the original snapshot. On next launch, an interrupted replacement marker triggers recovery of the original snapshot before any business writes. Interrupted WAL/SHM sidecars are quarantined, not replayed against the original snapshot. Internal rollback files are retained in Application Support/PRP; no live-WAL main-file-only copying is used as backup.

If startup reports a database error, do not uninstall or delete files. Retry after resolving storage/Keychain availability. Preserve the app container and latest external backup for recovery. There is no PIN bypass or automatic database reset.

Version strategy: the app writes backup `schema_version` 2 at database version 7, including all V2 session, schedule and Dinner-choice tables. It restores V2 backups and older V1 backups (database 1–6), which are migrated in staging before replacement. Typed V2 payloads (session prescriptions, actual records, alternatives) are decoded and validated during staging.

Tested: round-trip logical equivalence (including multiple V2 sessions and null vs zero weights), schema-6 → schema-7 migration and failed-migration rollback, invalid restore preservation, injected replacement failure, interrupted-replacement startup recovery, schema-5 → schema-6 migration with training/meals/batches/body data. Physical-device replacement installation remains a release check.
