# PRP implementation status

Updated: 2026-11-19, Asia/Shanghai.

## Current state

Phases 0–6 are implemented and have passed their acceptance checks. Plan system V2 (multi-session typed training, per-date diet, schema V2, migration 7) is complete. On 2026-11-19 the full suite passed: 34 unit tests and 8 UI tests; see the last section. Phase 7 backup/restore/upgrade and simulator checks pass. Final repository-layer regression and unsigned Release verification passed. Physical-device release checks remain unavailable: no iPhone is connected and no development team was selected.

The original plan, architecture, HTML mock and historical requirements are unchanged. This directory was not a git repository; no unrelated files were removed and no git history was created. Production startup contains no sample health records. Test fixtures require an explicit DEBUG test identifier and use separate SQLite/Keychain namespaces.

## Implemented phases

| Phase | Implementation and acceptance |
|---|---|
| 0 | SwiftUI iPhone app, Xcode project, shared scheme, unit/UI targets, standard-library project generator, README. Simulator build and launch passed. |
| 1 | Typed IDs, Decimal kg/lb conversion, canonical mg/thousandths, explicit unknown nutrition, calendar dates, injected clock/IDs, one SQLite actor, prepared statements, FK/WAL/FULL/timeout verification, checksum migrations and pre-upgrade SQLite snapshots. Persistence, constraints, rollback, corruption preservation and conversions passed. |
| 2 | Confirmed four-digit PIN setup and Keychain PBKDF2 verification, no recovery bypass, persistent tabs/mood, five palettes, reference Home layout and empty states. Setup/wrong PIN/relaunch/mood/tab UI checks passed. |
| 3 | Date-driven cycles, rest days, bounded stable slots, immutable session prescriptions, immediately persisted sets, ordered edits, elapsed segments/rest deadlines, exit/resume, final-only Finish, idempotency and compatible Last/Max. Unit and full-screen lifecycle UI checks passed. |
| 4 | Four meal cards plus Dinner, separate drafts/intake snapshots, Save/Log/Update/Undo, budgets and unknown nutrients, suggestions, explicit external/inventory choices, batch allocation/provenance, prep recipes/storage/expiry, manual raw Grocery checklist. Atomic/idempotent inventory and meal UI checks passed. |
| 5 | Dated weight upsert/correction/deletion, canonical units, sparse/empty/single-point chart, numeric unit axes and recorded-date ticks, history and derived Home training summary. Persistence and entry/relaunch/unit UI checks passed. |
| 6 | Versioned snake_case schemas/examples/prompts; scoped Files import; structural/business limits; preview/Apply; hashes/revision conflicts/stale preview checks; protected actual history; consistent seven-date reports with coverage, optional context/mood and point-in-time inventory. Unit, import UI and JSON Schema checks passed. |
| 7 | Complete logical backup; staged validation; controlled handle closure/replacement with original snapshot and interruption marker; automatic interrupted-restore rollback; real schema-5 → 6 upgrade fixture with training/meals/batches/body. Equivalence, failure rollback, invalid/future backup rejection and restore confirmation UI passed. |

## Environment and decisions

- Xcode 26.6 (17F113), Apple Swift 6.3.3, iOS 26.5 SDK/runtime.
- Tested simulator: iPhone 17 Pro, `5871D8A5-2D27-4864-9CAA-1A05975201FE`.
- Minimum iOS 16.0, proposed stable bundle identifier `com.personal.prp`; no signing credentials in source.
- SwiftUI → view models → application services → feature repositories → serialized SQLite. No ORM/backend/model API/cloud sync.
- Six ordered database migrations; JSON schema version 1 and app version 1.0 are independent.
- Muted UI colors are slightly darker for contrast. Native system file/forms/confirmation controls supplement the preserved Home/cards/tabs/session structure. Max uses actual highest load, not an estimated 1RM.
- Forgot PIN has no bypass. Database or Keychain failures do not reset or reseed data.
- Rest notifications and other optional integrations are not enabled.

## Verification evidence

Full suite before final architecture cleanup:

```sh
xcodebuild -project PRP.xcodeproj -scheme PRP -destination 'platform=iOS Simulator,id=5871D8A5-2D27-4864-9CAA-1A05975201FE' -derivedDataPath .build -parallel-testing-enabled NO test
```

Passed 23 unit tests and 7 UI tests; `/tmp/prp-final-tests.log`, `.build/Logs/Test/Test-PRP-2026.11.17_09-24-32-+0800.xcresult`.

After Grocery and duration-input changes, all 24 unit tests plus meal/training UI regressions passed:

```sh
xcodebuild -project PRP.xcodeproj -scheme PRP -destination 'platform=iOS Simulator,id=5871D8A5-2D27-4864-9CAA-1A05975201FE' -derivedDataPath .build -parallel-testing-enabled NO -only-testing:PRPTests -only-testing:PRPUITests/LaunchTests/testMealDraftLogUndo -only-testing:PRPUITests/LaunchTests/testTrainingExitResumeBackgroundRelaunchAndFinish test
```

Log `/tmp/prp-final-regression.log`. Recorded-date chart correction separately passed `-only-testing:PRPUITests/LaunchTests/testWeightEntryRelaunchAndUnitChange`; log `/tmp/prp-body-chart-final.log`.

```sh
python3 scripts/validate_contracts.py
python3 scripts/verify_simulator_update.py --device 5871D8A5-2D27-4864-9CAA-1A05975201FE --app .build/Build/Products/Debug-iphonesimulator/PRP.app
xcodebuild -project PRP.xcodeproj -scheme PRP -configuration Release -destination 'generic/platform=iOS' -derivedDataPath .build-release CODE_SIGNING_ALLOWED=NO build
```

All three schemas and their complete fixtures pass. Simulator replacement install and relaunch preserved 15 databases with 4 sessions, 3 intake revisions and 2 weights (test data); `/tmp/prp-replacement-install.log`. Unsigned iOS Release build passed; `/tmp/prp-release-final.log`. This is not a signed device installation.

Final feature-repository separation full suite passed: **24 unit tests + 7 UI tests**, no failures; `/tmp/prp-final-architecture-tests.log`, `.build/Logs/Test/Test-PRP-2026.11.17_23-18-46-+0800.xcresult`.

Final profile-repository/domain-file cleanup passed all 24 unit tests using the standard command plus `-only-testing:PRPTests` (`/tmp/prp-final-unit-check.log`). Final unsigned iOS Release command above passed (`/tmp/prp-final-release-check.log`). Home, session and corrected Body screenshots were visually inspected and retained in `docs/archive/verification/`.

The UI plan fixture now derives future dates at test launch so the import test remains reproducible after the sample's illustrative calendar week. Final focused import check passed: `/tmp/prp-final-import-check.log`.

Final delivery checks passed: **25 unit tests** (including historical batch nutrition after a catalog update) and the meal Log/Undo UI regression; `/tmp/prp-delivery-tests.log`, `.build/Logs/Test/Test-PRP-2026.11.17_23-27-36-+0800.xcresult`. Command: the standard test command above plus `-only-testing:PRPTests -only-testing:PRPUITests/LaunchTests/testMealDraftLogUndo` before `test`.

The final Train Today/Finished card styling passed the training lifecycle UI test (`/tmp/prp-final-training-style.log`); its Finished screenshot was visually inspected and retained as `docs/archive/verification/TrainFinished.png`. Final unsigned iOS Release build passed (`/tmp/prp-delivery-release-final.log`). The latest replacement-install check preserved **23 databases, 5 sessions, 4 intake revisions and 4 weights**, then verified relaunch (`/tmp/prp-final-replacement.log`).

## Resolved issues during implementation

- Initial sandbox prevented CoreSimulator access; unrestricted retry worked.
- Simulator preflight Busy failure resolved by restart and serial testing.
- PIN focus transition fixed; DEBUG flag added explicitly for isolated fixtures.
- Tests now bundle JSON fixtures: reading the Mac Documents path from the simulator blocked in file open.
- Explicit acronym handling fixes Foundation's `batch_i_ds` output to `batch_ids`.
- Unit display rounding no longer writes canonical weights when completing unedited sets.
- Weight date ticks use actual business-date positions, avoiding local-calendar label drift.
- Existing inventory batches retain their original nutrition reference after catalog updates; explicit batch selection uses that snapshot, and automatic allocation skips incompatible references.

## Remaining release checks

No physical iPhone was listed by `xcrun xctrace list devices`. Team/provisioning, actual phone OS compatibility, real-device Files providers, lock-screen/keyboard/accessibility behavior and replacement/signing-renewal installation must be checked on the user's device. Do not use real records until the device backup/update checklist passes. See `docs/guides/DeviceRelease.md`.

Schemas/examples: `Contracts/`; specialist prompts and contract units/revision rules: `Contracts/README.md`; weekly workflow: `docs/archive/v1/WeeklyWorkflow.md`; backup/recovery: `docs/archive/v1/BackupRestore.md`; decisions: `docs/archive/v1/ImplementationDecisions.md`.

The initial default simulator PIN test used `4567` before DEBUG isolation was corrected. See `docs/archive/verification/README.md`; fresh installations require user setup and there is no code-level default PIN.

## 2026-11-18 — Actual first-import contract audit

Delivered `Contracts/prp_plan.schema.json`, `Contracts/prp_plan.first_import.example.json`, and Chinese `Contracts/prp_plan.import_rules.md`, traced to the production parser, structural validator, domain rules and repositories. Tightened the Schema to existing validation (nonnull targets 0–10000, positive quantities, empty batch IDs, nonempty names), removed unrelated report definitions, and documented relational/date/conflict rules. Production import behavior is unchanged.

Created a separate simulator (`1B0745DC-83EC-4F2B-A54D-34F1CE79DA63`) and used a UUID temporary SQLite database. All 5 ExchangeTests passed, including exact delivered JSON parsing/validation/preview/apply into an empty migrated database, foreign-key integrity, duplicate no-op and rejection boundaries. Counts: 1 plan, 1 version, 1 food, 2 exercises, 7 scheduled dates, 35 meal drafts, zero actual sessions/intakes/batches. Existing simulator and phone databases were not used. New fixture resource added without regenerating user signing settings.

All Schema checks and the new example pass `python3 scripts/validate_contracts.py`. Exact test command and result path are in `Contracts/prp_plan.import_rules.md`; retained output in `docs/archive/verification/FirstImportTests.log`. Example dates are 2026-11-18–24; later use must update the dates as documented.

## Plan system V2 — complete (2026-11-19)

Requested 2026-11-18. No AGENTS.md exists in the workspace or parent directories. Approved design, signing configuration, legacy records and unrelated work were preserved; no user database was used.

Implementation sequence (all done):
1. Typed V2 training/day/session and daily diet contracts; strict parser and deterministic V1 adaptation.
2. Additive checksum migration 7 with pre-migration snapshot; immutable session prescriptions (trigger), separately persisted actual data/timers and Dinner choices. Legacy tables/history retained.
3. Transactional V1/V2 import through one service, stable identities, hash/revision conflicts, preview fingerprint rechecked at Apply, history protection.
4. Multi-session execution (one active at a time, across legacy and V2) and daily diet services; unknown values, Dinner alternatives, inventory semantics.
5. Train/session, Home and Diet UI in the existing design; plan export, week report V2 and backup V2.
6. V2 schemas/examples/rules, real-service temporary-database tests, migration/restore rollback, simulator UI and Release builds.

Work completed on 2026-11-19 after auditing the 2026-11-18 state (which built and passed all unit tests but was unfinished):
- **Fixed: empty set inputs blocked Exit.** Actuals no longer inherit targets, but an empty field was treated as invalid input, so tapping ✓ on an empty set made "Save & exit" fail with "Correct set inputs first". Empty is now unknown (null). Completing requires actual weight and reps (0 for no added load) and shows a clear message otherwise. Same rule applies to V2 strength and timed items. This made the legacy training UI test fail; it now passes and also checks the refusal.
- **Fixed: V1 Dinner time was invented.** The V1→V2 adapter wrote Dinner as `20:00`; it now keeps the V1 `FLEXIBLE` unscheduled Dinner. V2 validator and Schema accept `FLEXIBLE` only for Dinner.
- **Fixed: editing distance/duration stopped a running item timer or cleared completion.** Only completion stops the timer, and edits keep the completion state.
- Train week strip now shows V2 day status (✓ all finished, ◐ partial, – rest, · other) and refreshes after a session is left or finished. Durations display in minutes when whole (e.g. 50–60 分钟). Bottom Back/Finish bar uses the same contrast as the legacy session.
- Regenerated `prp_plan.v2.first_import.example.json` for 2026-11-20–26; the previous 2026-11-18 start was already in the past and would be rejected on import.
- Added `Contracts/prp_plan.v2.import_rules.md`, V2 version strategy in `Contracts/README.md`, V2-aware prompts, workflow, backup and decisions docs, plus `sample_week_report.v2.json` and `sample_backup.v2.json` (real exports from the acceptance test, now schema-checked by `validate_contracts.py`).
- Added DEBUG-only `--plan-v2-fixture` (real import path, isolated test database) and UI test `testV2MultipleSessionsMixedNavigationExitResumeRelaunchAndFinish`. Updated the import UI test: V1 files now render as adapted V2 sessions, not legacy cards.

Compatibility strategy: plan `schema_version` 1 and 2 import through `PlanV2Service`. V1 becomes one session per training day with hash-derived stable IDs, known weights kept and the V1 content hash kept, so earlier imports are recognised as duplicates. Reports are written as V2. Backups are written as V2 (database 7), and V1 backups (database 1–6) restore through staged migration. Details: `Contracts/README.md`, `Contracts/prp_plan.v2.import_rules.md`.

### V2 verification evidence (2026-11-19)

Isolated simulator `PRP-Import-Contract-Verification` (`1B0745DC-83EC-4F2B-A54D-34F1CE79DA63`), Xcode 26.6, iOS 26.5 runtime:

```sh
python3 scripts/validate_contracts.py
xcodebuild -project PRP.xcodeproj -scheme PRP -destination 'platform=iOS Simulator,id=1B0745DC-83EC-4F2B-A54D-34F1CE79DA63' -derivedDataPath .build-contract -parallel-testing-enabled NO test
xcodebuild -project PRP.xcodeproj -scheme PRP -configuration Release -destination 'generic/platform=iOS' -derivedDataPath .build-release CODE_SIGNING_ALLOWED=NO build
```

- **34 unit tests passed, 0 failed**, including 7 `PlanV2Tests`.
- **8 UI tests passed, 0 failed**, including the new V2 multi-session test.
- Result bundle: `.build-contract/Logs/Test/Test-PRP-2026.11.19_20-25-52-+0800.xcresult`; log copy `docs/archive/verification/V2FullSuite.log`; screenshots `docs/archive/verification/V2SessionFinalItem.png`, `V2AllFinished.png`.
- All 8 schemas plus both plan examples and all four sample report/backup fixtures validate.
- Unsigned iOS Release build: **BUILD SUCCEEDED**.

### Remaining limits
- Physical-device checks remain open as before: no iPhone connected and no team selected. See `docs/guides/DeviceRelease.md`.
- The fixed example becomes unimportable after 2026-11-20. Regenerate it with `python3 scripts/generate_v2_contracts.py YYYY-MM-DD`. Tests use an injected clock and are unaffected.
- V2 actual durations are whole seconds and distances whole metres. There is no per-stage actual log for intervals; the interval guide is derived from the item timer.
- A strength set can only be marked complete with both actual weight and reps. Bodyweight work needs an explicit 0.
- The app does not run a JSON Schema engine; the Swift validator is authoritative (see the rules document).

## Import/Export by dates, module actions, Clear (2026-11-19, later)

User-requested changes and decisions (confirmed by the user): import only the selected dates that the file covers; overwrite **everything** on those dates, including recorded sessions and logged meals, after confirmation; Clear removes all training and diet data; Export produces a report for the selected dates.

- **Import** (Health tile → Import): page 1 picks the date range; page 2 chooses the file, shows the file window, the dates to be imported and exactly what will be overwritten, then **Import**. If existing data would be replaced, a "覆盖已有数据？" confirmation is required. `PlanV2Service.preview(_:selection:)` / `apply(_:confirmOverwrite:)`; per-date `clearDate` deletes children first and restores inventory taken by deleted intakes. Plan files may start in the past. Re-importing a stored revision re-applies it.
- **Export** (Health tile → Export): report for any 1–366 date range (`ReportService.build(range:)`), latest plan file, full backup and restore.
- **Clear** (Health tile → Clear): confirmation alert, SQLite snapshot, then `HealthDataService.clear()` removes 30 training/diet tables; profile, settings, mood and body weight remain.
- Home tiles Health / Mind / Finance / Connect each have Import / Export / Clear; Mind, Finance and Connect are disabled until those modules hold data. The old global Import/Export row was removed.
- Report schema: `days` now 1–366 (`prp_week_report.v2.schema.json`, combined schema regenerated). Docs updated: `Contracts/prp_plan.v2.import_rules.md` §1/§4/§5/§7/§8, `Contracts/README.md`, `docs/archive/v1/WeeklyWorkflow.md`, `docs/archive/v1/BackupRestore.md`, `docs/archive/v1/ImplementationDecisions.md`.
- UI mock: `docs/mocks/PRP_UI_Mock_v2_Train_Diet.html` (Train overview, strength and interval session pages, two Diet days; illustrative example data).

Tests: new unit tests `testDateRangeImportOverwritesRecordsOnlyAfterConfirmation`, `testPastFileImportsOnlySelectedDatesAndReportUsesAnyRange`, `testHealthClearRemovesTrainAndDietButKeepsBodyMoodProfileAndSnapshot`. The former snapshot-protection test was replaced because the user chose full overwrite. UI test `testImportByDatesOverwriteConfirmationAndClear` replaces `testImportPreviewApplyRendersPlan`; the restore UI test now opens Health → Export. Results are recorded below.

Verification (same isolated simulator and commands as the V2 section): **36 unit tests passed, 0 failed** (9 `PlanV2Tests`); **8 UI tests passed, 0 failed**; all contract schemas and fixtures validate; unsigned iOS Release build succeeded. Result bundle `.build-contract/Logs/Test/Test-PRP-2026.11.19_22-02-28-+0800.xcresult`, log `docs/archive/verification/DateImportFullSuite.log`.

Limits: overwriting on import is permanent; there is no undo other than restoring a full backup (Clear additionally leaves a `pre-clear-*.sqlite` snapshot in the app container). Not yet run on the physical iPhone.

Follow-up (2026-11-19): tile actions are icons (Import `square.and.arrow.down`, Export `square.and.arrow.up`, Clear `trash`; VoiceOver labels Import/Export/Clear). Import is a centred pop-up window over the whole screen (two steps; overwrite confirmation is a centred alert) instead of a bottom sheet. Export and Clear presentation unchanged.

## UI update to PRP_UI_Mock.html (2026-11-20)

The user updated `PRP_UI_Mock.html` (2026-11-19 23:06) and asked for the app UI to follow it, without needing to match the existing schema exactly. Decisions confirmed by the user: Import/Export as full pages (replacing the pop-up), add Pause on timed session pages, extend the plan format for run/yoga details, and two-level Clear.

- **Home:** mood row; module tiles with a main button, a stats row (7-day sessions and minutes, today's status) and an icon row for Import / Export / Clear. Mind, Finance and Connect stay disabled. Lock button ◈.
- **Import page:** ‹ Home · Health · 1/2, step bars, date presets (接下来 7/14/30 天, 全部日期, 自定义) with From/To, existing-data note, then Next. Step 2: date summary, file picker, 使用示例数据 / 示例文件 ↓ (bundled example moved to today), preview (training/diet days, overwrite counts, ignored days, overwritten date chips), Import, centred 覆盖已有数据？ dialog.
- **Export page:** presets (近 7/30 天, 本周计划, 全部数据, 自定义), preview counts, ↓ Export JSON (report for 1–366 dates), Backup card (full backup, restore with centred confirmation, latest plan).
- **Train:** dark Today card per session (kind tag, summary, Start / Resume / ✓ Finished, minutes and counts), week arrows, date cells with session name and ✓ / ◐, selected-day cards with item rows and Start session.
- **Session:** ‹ Exit, kg⇄ / pace-unit⇄ / Auto on-off, dark clock with ● Live / Paused and ❚❚ for timed pages, weighted step bars, page counter. Strength: Last / PR, set cards with large kg / reps inputs and ✓, target line, Rest ↻ / Skip, set count. Run segment: Target / Last avg, countdown (+ over time), progress, cue, actual pace with = Target, Next row. Yoga / meditation: HOLD ring countdown, cue, ✓ 完成 / 撤销, Auto advance. Finish dialogs per mock (run: pace unit, per-segment actual, average, feel; yoga: poses done and feel; strength: sets). Exit dialog.
- **Diet:** Meals / Prep; intake card (with day ‹ ›, planned and remaining line), meal cards (time, title, status, Edit ↗, ingredients, kcal, Log ✓ / Undo), Dinner card (green border, 晚餐余量 box, Suggestion / draft / logged, Customize, alternatives chips, Refresh suggestion). Dialogs: meal editor (quantities, source, add food, Save draft / Log / Update log), 晚餐建议 Customize, Batch. Prep: batches and Grocery.
- **Body:** ＋ Weight and kg⇄, latest weight and chart, History (tap to edit or delete) and a centred weight dialog.
- **Data:** plan V2 optional `summary`, `target_pace_sec_per_km`, `cue` (hash-compatible); timed actual records gained per-segment splits/paces/done/average; migration 8 adds `session_runs_v2.feel`; `SessionV2Service` gained go(step), pause, toggleDone, setPace, setAveragePace, rest, finish with feel, lastAveragePace; `HealthDataService.clear(includeRecords:)`; `HealthQueries` for page counts; `PlanV2Sample`; dinner `suggestDinner(budget:prefs:foods:)`. Contracts regenerated (plan V2 optional fields; report timed actual and feel; backup database version 7–8); new V2 samples exported by the tests.
- **Fixed during verification:** modifiers attached to an `EmptyView` (file pickers, page tasks) never ran; the pages now use a real container.

Tests: new `SessionStepsTests` (5) for pages, splits, pause, paces and feel, pace units, optional fields and hash, imported-only Clear, and dinner suggestion. `PlanV2Tests` updated for database version 8 and full Clear including body weight. UI tests: V2 session test rewritten for per-segment pages, Pause and the Finish dialog; import/Clear and restore tests updated for pages and dialogs; new `testMockScreensTour` (screenshots).

Verification (isolated simulator, same commands): **41 unit tests passed, 0 failed; 9 UI tests passed, 0 failed**; all schemas and fixtures validate; unsigned iOS Release build succeeded. Result bundle `.build-contract/Logs/Test/Test-PRP-2026.11.20_08-17-56-+0800.xcresult`, log `docs/archive/verification/MockUIFullSuite.log`, screenshots `docs/archive/verification/Mock_*.png`.

Limits: the mock's prp_health format (weights, grocery and stock inside the import file) is not adopted. Import stays `prp_plan` (V1/V2), and Export writes the report, because those keep the revision and overwrite rules. Mock data such as 7 fixed blocks and the 4-meal template is replaced by the plan's own sessions and daily meals. Not yet run on the physical iPhone.

## UI update to the 12:08 PRP_UI_Mock.html — Health round (2026-11-20)

The mock changed again (2026-11-20 12:08). It adds a new navigation model, the Mine area and a complete Finance module. User decisions: do Health now and Finance next round; the exercise video field exists but stays empty for now (no upload, links or network); exchange rates will be manual-only (for the Finance round); finished training records may be deleted with confirmation.

- **Navigation:** Home is a standalone page with no tab bar. The Health tile ("Train · Diet · Body · Mine") opens the Health area with ‹ Home · HEALTH and tabs Train / Diet / Body / Mine. Import and Export have no tab bar. The Finance tile stays Soon.
- **Mine:** 动作库 (search, kind chips, PR or count, editor with name / kind / tags / cue, records, delete), 历史 (7-day count, minutes, total; detail with per-item lines; delete record with confirmation), 食物 (search, imported read-only, custom create / edit / delete with in-use protection), 常用餐 (create, edit, delete, 用到今天).
- **Diet:** the meal editor has 载入常用餐… and 存为常用餐.
- **Session:** demo-video placeholder on strength, yoga and meditation pages.
- **Clear:** the "include local records" level also clears the exercise library, custom foods, saved meals and dinner preferences.
- **Data:** migration 9 (`exercise_library`, `saved_meals`, `foods.origin`); `MineService`; library sync on plan import; backup validation of saved meals; backup schema accepts database 7–9 (34–36 tables).
- **Fixed during verification:** reloading after deleting a history record reset Mine to its first tab; the sub-tab and filter are now kept.

Tests: new `MineTests` (4) for library sync, edit, delete without resurrection and records/PR; history list, detail and delete restoring the schedule; food library rules and saved meals applied to a draft; Clear levels and backup round trip with the new tables. Upgrade tests now compare only the columns the older version had (migration 9 adds a defaulted column to `foods`). UI tests updated for the new navigation; new `testMineLibraryHistoryDeleteAndSavedMeal`; the screenshot tour includes Mine.

Verification (isolated simulator, same commands): **45 unit tests passed, 0 failed; 10 UI tests passed, 0 failed**; all schemas and fixtures validate (new V2 samples at database 9); unsigned iOS Release build succeeded. Result bundle `.build-contract/Logs/Test/Test-PRP-2026.11.20_13-04-57-+0800.xcresult`, log `docs/archive/verification/MineFullSuite.log`, screenshots `docs/archive/verification/Mine_*.png`.

Not yet done (by decision): the Finance module (accounts, multi-currency, entry keypad, budget, statistics, `prp_finance` import/export, Finance Clear) is the next round, and demo video upload, links and playback are deferred. Not yet run on the physical iPhone.

## Train update to the 13:41 PRP_UI_Mock.html (2026-11-20)

The mock changed again at 13:41 (Train, Diet, Prep, Mine and foods). The user asked for Train first. Decisions: the exercise library itself stays as it is for now; Train uses library names, tags and cues; Diet / Prep / 食物 · 补剂 data rules wait for the Diet round; history continues to record each finished training.

- Week header shows the date range while today is selected, otherwise **回到今天**.
- PRP wordmark (Home, Import, Export) carries the app mark (green square, lime diamond, paper centre).
- Library-driven names, tags and cues across the Train overview and session pages (`LibraryIndex`), with stable source keys for plan-derived library rows.

Tests: new unit test `testTrainUsesLibraryNamesTagsAndCuesAfterRename`; new UI test `testTrainUsesLibraryNamesAndBackToToday`. Results are recorded below.

Verification: **46 unit tests passed, 0 failed**; unsigned iOS Release build succeeded; all contract checks pass. Full UI run (`Test-PRP-2026.11.20_13-57-44`): 9 of 11 passed. The other two failed with 20–37-minute event-synthesis timeouts while the Mac's load average was about 63 (other processes saturating the machine). Rerun on a fresh simulator boot, both passed in normal time (63 s and 24 s; `Test-PRP-2026.11.20_15-04-51-+0800.xcresult`). Not yet run on the physical iPhone.

## Health v3 — spec "PRP Health — Data Schema & Logic Spec" + 23:05 PRP_UI_Mock.html (2026-11-21)

The user asked to update the app to the new spec and mock. Scope is Health (Train, Diet, Body, Mine, Import/Export,
Clear); Finance stays out. Decisions (user, 2026-11-20): workouts get `skipped` + optional `skipReason`; dinner is an
ordinary meal slot — no record shows 没有, nothing is suggested automatically, a `suggested` meal only comes from
planning (＋ 安排 preset or an import). The spec's dinner-preference / automatic leftover suggestion is not built.

- **Data model.** `PRP/Domain/HealthTypes.swift` mirrors the spec types (ExerciseCategory → Exercise variant with
  setsReps / timed / run Setting → SupersetExercise; TrainingSession; Workout planned/done/skipped with ActualRecord;
  Meal planned/suggested/logged; SavedMeal; FrozenPrep / FrozenUsage; MacroTarget / DailyMacroTarget; weights).
  Derived rules (estSec, run average pace, PR only from `isPrTest`, Last, display range ±14 days, FIFO) are pure
  functions in `HealthCalc.swift`.
- **Storage.** Migration 10 creates `health_records(kind,id,date,payload JSON)`, moves body weights and the unit
  setting over, and drops the Plan V2 training/diet/plan/library/inventory tables (Migration.run writes a
  `pre-migration-9-*.sqlite` snapshot first). `HealthStore` saves diffs per record in one transaction.
  Migrations 5 and 6 moved byte-for-byte to `LegacyMigrations.swift`.
- **Sample data.** Written on first launch (spec 示例数据): 20 categories / 23 variants / 1 superset, weekly plan
  today − 6 weeks … + 14 days with done, missed and skipped items, logged/planned meals from 7 saved meals,
  42 weights, 2 day targets, 4 frozen batches. Clear removes it.
- **Screens** (`PRP/Features/Health`): Train (Today card, week calendar with display-range limits, session and
  workout cards incl. Skipped + reason), full-screen session (setsReps with Last/PR and rest timer, supersets by
  round, timed ring with Auto, run segments with signed countdown and actual pace, Finish with Skipped cards and
  quick reasons, pace unit, average pace, heart rate, feel; Exit = Save & exit; closing the app pauses the clock),
  Diet (day wheel, intake vs target, six meal slots, 没有 + ＋ 安排, 不吃, editor, Log/Update/Undo with FIFO
  deduction), Prep (frozen cards, manual use/undo, converter, batches), Body, Mine (library with video link /
  local upload ≤ 300 MB / YouTube embed, variants add/delete with in-use protection, training and meal history
  with date filter, foods/supplements, goals), Import/Export (prp_health v3, see `Contracts/prp_health.v3.md`),
  two-level Clear with a pre-clear snapshot.
- **Removed.** Plan V2 import, week report, the full-database backup/restore page and their services, repositories,
  views, fixtures and tests (the export JSON is now the portable copy). The V1/V2 contract files remain for reference.
- **Tests.** Unit: `HealthTests` (13). UI: `LaunchTests` rewritten for the new screens; `--ui-today YYYY-MM-DD` (DEBUG)
  pins today and `--no-sample` starts empty.

Verification (iPhone 17 Pro simulator, iOS 26.5, `--ui-today 2026-11-20`): **22 unit tests passed, 0 failed**
(13 HealthTests). **8 UI tests passed**: launch, PIN/mood/empty diet, train sessions with skip reason and finish,
exit/resume across relaunch, diet log/undo/arrange dinner, weight entry, import sample then Clear, Mine tour
(screenshots in the xcresult bundles under `.build/`). Fixed during verification: container accessibility
identifiers hid the buttons inside cards; tall centred dialogs could not scroll (DimDialog now scrolls when the
content is taller than the screen). The machine load average reached 16–47 during UI runs; one weight-test rerun
timed out at launch and passed on a fresh simulator boot. Not yet run on the physical iPhone.

## Health v4 — Implementation Guide, step by step (2026-11-21)

Source of truth: `docs/health/health-schema-spec.md` (rules),
`docs/health/health-implementation-guide.md` (order, acceptance, test cases), `docs/mocks/PRP_UI_Mock_v1_Base.html`
(copy and interaction only), `docs/seed/PRP_library.json` + `docs/seed/PRP_plan_week1.json` (the only seed and test data).
The v3 Health code above was replaced; its `health_records` table is left in the app database unread
(migration 10 is kept byte-for-byte in `LegacyMigrations.swift`).

- **Layout.** Rules are a local Swift package `Packages/PRPHealth` with no UI dependency:
  `HealthModel` (schema v4 types), `HealthDomain` (dates, macro / portion rules, Train display copy, calendar
  window, estSec), `HealthExchange` (prp_library / prp_plan validation, preview, merge, first-launch seed),
  `HealthStore` (own SQLite file `<app db>-health.sqlite`: one table per entity, indexes on session(date),
  session(date, ord) unique, workout(session_id), workout(session_id, ord) unique, meal(date, meal_session) unique;
  `PRAGMA user_version` migrations; change sets applied in one transaction). `swift test` runs the rule tests on
  the Mac in under a second.
- **Step 1 — data layer + import (done).** User answers (2026-11-21): seed = the two JSON files only, no past
  records; dates before today are never imported, import page default = next Monday–Sunday (on a Monday that is
  the following week); library conflicts ignore prKg and video, overwrite keeps the App's when the file has none;
  (date, order) clash with kept training → bumped to the next free order; a planned session re-dated by id moves;
  ids of started / done training reject the whole file and are listed; the file's total macro target is used
  when the App has none, otherwise only with the 「替换 App 的总设定」 box; limits as in the mock's validator;
  overwriting a date follows Spec #7 literally (that date's unlogged meals and day target are removed even if
  the file has none for it); a slot already logged in the App keeps its meal and the file's is not counted.
- **Step 2 — Train read-only (done).** Today card, Monday–Sunday week strip (± 14 days, back to the earliest
  record; out-of-range days grey and not tappable; a new week selects its first tappable day), session cards
  (title / plannedStart / plannedMin–Max), workout cards (setting summary with ranges, /侧, 重量待定, Bodyweight,
  supersets with A1/A2 and the rest range, run segments). Start / Resume buttons are visible but inactive until
  step 3. Import page (dates → file → preview → confirm) is live; Diet and Mine show a placeholder until steps 4–5;
  Body is out of scope; Export and Clear are disabled (step 6 / Spec 待定).

Verification (2026-11-21): `swift test` in `Packages/PRPHealth` — **73 passed, 0 failed** (import 47 incl. store,
Train display / calendar 20, dates 2, seed 2…). Simulator (iPhone 17 Pro, `--ui-today 2026-11-21`): app unit tests
**9 passed**; UI tests **4 passed** — launch, PIN/mood, Train Week 1 (11/25 Yoga 07:20 · 45 min / 9 and Chest
16:30 · 60 min / 3, grey days, 12/05 limit), import into an empty App (plan rejected → library → plan → re-import
confirm). One run failed on a test mistake (the calendar already jumps to the first imported date) and passed after
the fix. Load average ≈ 3 during the run.
Display decisions (user, 2026-11-21): a new week selects its first tappable day (Spec); everything else as the
mock — superset card shows the upper rest only (「每轮休息 1:30」; the range is on the rest bar in training), setting
summaries end with 「· 休息 m:ss」, run segments without a target show 「· —」, timed sets with different lengths read
「3 × 60s / 45s / 30s」, and 「示例 · Week 1 计划」 switches the import range to 全部日期.
- **Step 3 — training runtime (done).** New package module `HealthRuntime` (pure, time passed in):
  `ActiveSession` (drafts, page / set cursor, session clock, the one running timer, rest, Auto, hiddenAt,
  heartbeat, Finish input) and `TrainingRuntime` (start, pause / resume, Save & exit, free paging, strength ✓ with
  「请先填写重量」 and rest intervals, supersets by round, timed sets with Start / Auto / −5s +5s within the range /
  ↻ / undo, run with one Start and segments advancing by planned time — background time is caught up on return —,
  segment preview / edit / skip, leave warning, Finish summary and save, PR from `isPrTest`, delete record,
  cold-start recovery). Store migration 2 adds the `active` row; start and finish write it in the same transaction
  as the session. User decisions (2026-11-21): while the App is in the background a system notification is sent
  when a set / segment reaches its target (permission asked at the first Start); the screen stays on while the
  training screen is open. Guide's 「2 组未完成」 for strength follows the Spec / mock wording 「2 组没有打勾」.
  The session pause button also pauses a running set timer (mock). 「删除记录」 exists as a rule; its button comes
  with the Mine history in step 5. Videos: YouTube / http(s) links play; Week 1 has none (「▶ 暂无示范视频」).
  Fixed during UI testing: the Finish dialog switched layout when the keyboard appeared and lost typed values (it
  now always scrolls); number pads got a 「完成」 key.

Verification step 3 (2026-11-21): `swift test` **116 passed** (39 runtime tests covering every row of Guide 训练 +
store active-row tests). Simulator: app unit **9 passed**; UI **8 passed** — strength finish (重量待定, 1/3 → done,
没有打勾, quick reason), exit → relaunch → Resume with draft, timer leave warning, Auto at 30 s, run (one Start,
下一段, Finish asks to stop, pace + HR + RPE in the dialog), killed while timing → 「App 被关闭过，训练已暂停 ·
当时的计时未保存」, plus the step 1–2 tests.
- **Step 4 — Diet (done).** `HealthDomain/Diet.swift` + `Prep.swift`: macros always from the ingredient library
  (kcal = P×4 + C×4 + F×9; 适量 adds nothing), day target (daily setting else total), automatic tags (explicit
  macroTags, else the largest calorie share; 0 kcal → none, picker group 其他; supplements only under 补剂),
  quantity rules with the mock's messages, Log (planned items → logged + macro + loggedAt; future days refused;
  never touches frozen prep), Undo, 不吃 / 恢复 (logged meals need Undo first), ＋ 安排 (empty meal + editor),
  editor Save draft / Log / Update log (as the mock: logging from the editor also updates the planned items),
  「有未应用草稿」. Prep: three kinds (mock names, default ratio, portion), FIFO manual usage with allocations,
  undo, new batch, delete batch; change sets now carry frozen prep / usage writes. Diet page: Meals (week strip
  with logged kcal, intake card, six cards, editor) and Prep. Number pads got a 「完成」 bar app-wide.
  Week 1 planned totals match the Guide exactly (2,553 / 197.5 / 257.9 / 81.3 … 2,549 / 200.6 / 257.2 / 79.8).

Verification step 4 (2026-11-21): `swift test` **140 passed** (23 Diet / Prep rules incl. every row of Guide 饮食;
Week 1 daily totals exact). Simulator: app unit **9 passed**; UI **10 passed** (new: Diet meals — day target 2,550 ·
当日设定, Log / Undo, 不吃 / 恢复, editor 1.5 个 rejected, ＋ 安排 on 11/30 with total 2,650; Prep — new batch, FIFO use,
undo).
- **Step 5 — Mine (done).** `HealthDomain/MineLibrary.swift`, `MineHistory.swift`, `MineFoodsGoals.swift`.
  动作: search by name / body part, type filter, rows with PR and video mark, category dialog (name, type, muscles,
  manual PR in kg / lb, cue, YouTube / http link, remove video), variants with summary, run segments, last three
  actual records and id, new variant (setsReps / timed / run lines 「名称 分钟 速度 单位」 → that segment's target
  pace), delete limits (variant used by a workout or superset; category with planned / recorded training — such a
  category also keeps its type). 训练 / 饮食历史: presets 近 7 天 / 2 周 / 4 周 / 6 周 + 自定义 within the last 6 weeks,
  stats, grouped rows with ✓ / ✕ tags and reasons, run paces, session detail with 删除记录 (done → planned), meal
  day detail. 食物 (user answer A): imported ingredients read-only; new foods / supplements use 100 g / 1 个 / 1 scoop,
  kcal from P×4 + C×4 + F×9, optional multi tags (supplements none); ids 「ing_<timestamp>」 mark them as custom;
  delete only when no meal uses them. 目标: total setting with the 4 / 4 / 9 hint and split bar, Monday–Sunday day
  settings with note and 恢复默认. Change sets can now delete categories / variants / supersets / ingredients.

Verification step 5 (2026-11-21): `swift test` **153 passed**. Simulator UI: Mine library (manual PR 45 kg, delete
refused, new variant), training history + 删除记录, foods (built-in read-only, Tofu 83.2 kcal) and goals (11/30 day
setting) — passed. UI fixes were test-side only (a chip is a button; Chinese IME composition needs a commit tap).
- **Step 6 — export (done).** `HealthExchange/HealthExport.swift`: `prp_records` schemaVersion 4 with exportedAt,
  period, sessions (all statuses in the range), their workouts (actual, skipReason), meals (items + plannedMacro,
  logged { items, macro, loggedAt }, skipped, note), weights, macroTargets { default, daily }, refs (categories
  without video, variants incl. superset members and actual records, supersets, ingredients from plan and logged
  items). 适量 stays `qty: null`; a run without an average keeps `avgPaceSec: null`. Export page (Home → Health →
  Export): 近 7 天 / 近 30 天 / 本周计划 / 全部数据 / 自定义, preview counts, 「↓ Export JSON」 through the share sheet as
  `PRP_health_<from>_<to>.json`. Acceptance test: every referenced id is in refs; planned and actual both present.

Final verification, all six steps (2026-11-21): `swift test` **157 passed, 0 failed**. Simulator (iPhone 17 Pro):
app unit **9 passed**; UI **14 passed** (launch, PIN/mood, Train Week 1, import into empty App, strength finish,
exit/resume + timer, run finish, killed while timing, Diet meals, Prep, Mine library, Mine history, Mine foods /
goals, export). Still to check on a phone: system notifications in the background, screen staying on, share sheet.

Follow-up (user, 2026-11-21): (1) switching Train / Diet / Mine kept the previous tab's scroll position — the three tabs
were one shared scroll view. The shell now hosts them in a `TabView` (system tab bar hidden, the mock's bar kept),
one page each with its own scroll view that stays alive, so each tab keeps its own position (Home / Import /
Export are separate pages too). The first attempt (rebuilding the shared scroll view on every tab switch) was
replaced at the user's request; (2) 训练 and 饮食 history shared one date
range — each now keeps its own; (3) chip rows (history ranges, import / export ranges, quick reasons, timed sets,
run segments, history tags, date chips) used an equal-width grid that stretched across the row — they now use
`WrapLayout` (Components.swift): natural width, left-aligned, wrapping like the mock's `.chip-row`.
Not re-verified after the TabView change: only `testTabsScrollAndHistoryFilters` was run (passed); the full UI
suite was stopped at the user's request.

## Finance (钱袋 + 家当) — Implementation Guide, step by step (2026-11-21)

Sources: `docs/finance/finance-schema-spec.md` (rules), `docs/finance/finance-implementation-guide.md` (order, tests), `docs/mocks/PRP_UI_Mock_v1_Base.html` (copy / interaction only), `docs/seed/PRP_finance_seed.json`
(only initial data). The files are in `docs/`, not `docs/finance/` as the prompt said.

- **Layout.** Local package `Packages/PRPFinance` (depends on `../PRPHealth` for read-only Health types and the
  `HealthDate` week tools; PRPHealth is unchanged): `FinanceModel` (Spec types, Decimal money), `FinanceDomain`
  (pure rules), `FinanceStore` (own SQLite file, same pattern as HealthStore: table per entity + JSON payload,
  indexes on entries(date / account), items(area), links(ingredient), specs(item, unique item + spec name),
  logs(item, date); `PRAGMA user_version` migrations; change sets in one transaction).
- **User decisions (2026-11-21).** Accounts and currencies are set up by the user (add-account form gets
  opening date and opening balance); a card = accounts with the same institution + name; balance = opening +
  entries on / after the opening date; when recording, the amount the account was really charged can be entered,
  otherwise the system rate is used; statistics / budgets convert the account amount to the display currency at
  the current rate (mock valIn); the first settlement starts on the day the seed was written; after seeding nearly
  everything shows 补货 (expected).
- **Step 1 — data layer + seed (done).** Rules: rates / account amount / display value, balances, Mon–Sun week and
  month ranges, weekly total (Σ categories), monthly auto budget, spent (all expenses), spent outside budgeted
  categories + note, progress level and 剩余 / 超支 text, restock notes and area lists, unit prices (per 斤 / 个,
  per 100 g / ml / 个). Seed: 4 currencies, 12 + 5 categories, 15 items, 9 links (all ids exist in PRP_library.json),
  prep mapping, active areas, startedOn. Verification: `swift test` in PRPFinance **22 passed**; PRPHealth still
  **157 passed**. The Guide's 760 / 3257.14 were typos (user): weekly total 650 SGD, monthly 650 ÷ 7 × 30 = 2785.71 SGD; the local Guide copy has both rows corrected.
- **Step 2 — home block + 钱袋 navigation (done).** Rules (`FinanceDomain/WalletSetup.swift`): currencies (add needs a
  3-letter code, name and a valid rate; only added, unused, non-display currencies can be deleted; built-in ones
  are recorded at seeding), rates, display currency, categories (same-name refused per direction, delete = archive
  with a second tap when used, at least one per direction, its budget is removed), accounts (form offers bank /
  cash, one card = same institution + name with one account per currency, opening date + opening balances,
  a currency with entries cannot be removed, delete refused with entries / for the last card, second tap
  confirms), cards grouped by type, net worth (透支 only with a negative balance, distribution), budget editor
  (display currency, empty or 0 = none, live weekly total and monthly auto). `Category` is named `FinanceCategory`
  in code (clashes with the Objective-C runtime type). App: home shows Health | Mind, Finance across the row
  (钱袋 with this month / count / Export, 家当 with the six areas), Connect; 钱袋 has its own top bar and a five-slot
  bottom bar with the round ＋ (记一笔 in step 3); 统计 / 账单 / 家当 are placeholders until steps 5–6; 账户 has
  净资产 / 账户 / 设置 with the dialogs. Shell fix: the theme background is painted behind the TabView pages (the
  header strip had turned system white). Verification: PRPFinance `swift test` **32 passed**; UI test
  「JPY without a rate refused → with a rate → Mizuho JPY account」 passed. Full UI suite not re-run (user).
- **Step 3 — 记一笔 panel (done).** Rules (`FinanceDomain/Recording.swift`): new draft (expense, 买菜, the first
  card's first account and its currency; none without an account), direction / category / note (60 chars), keypad
  (9 characters, 2 decimals, ⌫ / C back to 0, one dot), switching currency converts what was typed (toast
  「US$59.00 → S$77.08」), picking an account with no amount takes its currency, conversion line
  (「≈ ¥x 计入 CNY 账户 · 1 USD = x CNY」, or 「实际计入 ¥x … （按账户实际扣款）」 when the real charge was typed),
  item-line checks and autofill (used by step 4's UI), save (请输入金额 / 跨区域 lines need amounts / 「还不能完成」
  when the total is below the items), occurredAt = now for today, 12:00 for past days, toast
  「institution · account currency 支出 amount」, 再记 / 完成 state, 超预算了 (week total, month total auto, the
  category's week / month; note when the category has no budget; income not checked), date labels with 周几.
  App (`Features/Finance/RecordSheet.swift`): the round ＋ (and 记一笔 in an account's detail) opens a sheet at 70%
  of the screen height that never scrolls (the keypad takes the space left; a compact layout below 800 pt),
  closed by the handle, the dimmed area or 取消; 还没有账户 → ＋ 添加账户 (the new account is picked); currency
  buttons; 「实际扣款」 switches the keypad to the amount the account was really charged (only when the currencies
  differ); account picker (余额, 管理账户 ›, ＋ 新增账户, 取消); date picker (今天 / 昨天 / 前天 / other, not after
  today); 超预算了 dialog (调整预算 / 知道了); 「还不能完成」 dialog. While the note is being typed the keypad hides.
  ＋ 物品 shows 「添加物品在第 4 步开发」. Fixture note: cards are sorted by institution (step 2), so the
  default account is the first card in that order. Verification: PRPFinance `swift test` **43 passed**; PRPHealth
  **157 passed**; UI tests `testRecordPanel` (402 × 874 simulator: fits at 70%, 请输入金额, CNY switch + 实际扣款,
  再记, 超预算了 with display CNY) and `testRecordPanelShortScreen` (sheet sized for a 740 pt screen, all controls
  inside, keys ≥ 32 pt) passed.
- **Step 4 — 物品行 (done).** Rules (`FinanceDomain/ItemLines.swift`): 选物品 — active areas (冰箱 / 厨柜), items
  按用量 first then 按产品 (pinyin order), hint 填个数 / 填重量 / 填规格和状态, multi-select across areas,
  「厨柜 · 2」, 「填写 N 个物品 ›」; 填写物品 — one card per item, 「＋ 同一产品的另一个规格」, back to 选物品
  keeps typed cards, cards checked in order (金额无效 / 个数要是整数 / 请填写重量 / 请填写规格名称 / 净含量无效 /
  同一个规格填了两次, also against lines already on the bill), then `Recording.addLines` raises the total to the
  items' sum; earlier specs (user decision) = 规格表 + specs on earlier bills, one per name, most recent first —
  picking one from a bill carries its brand / size / note into the line (settlement creates the spec from it), one
  already in 规格表 needs nothing extra; 「＋ 新物品」 (same fields as 物品设置): name required, the same name in
  the same area refused (user decision), 餐食扣 needs a Health ingredient, a Health ingredient links to at most
  one 按用量 item, valid 补货线 / 现在大约有, the new item is picked right away. Purchases change nothing in 家当
  until settlement (step 6). App (`Features/Finance/ItemLineViews.swift`): 选物品 / 填写物品 / 添加物品 dialogs over
  the panel; the panel's item row shows the lines and scrolls sideways (mock); Health ingredients are read only
  for the link picker. Verification: PRPFinance `swift test` **49 passed**; UI test `testItemLines` (pick across
  areas + 新物品 → 鸡蛋 1.5 refused → qty / new spec with brand + size + 快没了 / another spec, duplicate refused →
  total 0 → 20, 跨区域 → 总金额 1 「还不能完成」 → 25 saved → next bill offers Skippy 颗粒 340g with 「Skippy ·
  340 g」 and Jif) passed; `testRecordPanel`, `testRecordPanelShortScreen`, `testFinanceCurrencyAndAccount`
  re-run and passed. Health code untouched.
- **Step 5 — 账单、统计、首页 tab、导出 (done).** Rules: `FinanceDomain/Bills.swift` — 账户范围 (全部账户 → card →
  currency accounts, indented; 「只是筛选」), 账单 periods 本周 / 本月 (default) / 上月 / 近 3 个月 (today − 89) / 全部 /
  自定义 (swapped when reversed), search 备注 · 分类 · 物品名 · 规格 (any case), 筛选 收支 + 分类 by name (「筛选 · 2」,
  「其他」 once under 全部), 清除筛选, summary in the display currency, grouped by day with 「支出 ¥x」 of the rows
  shown (user decision), rows 「账户 · 币种 · 时间 · 区域」 + 「计入 ¥x」, at most 300, detail (分类 / 账户 / 日期 /
  计入账户 / 区域 / each item line), delete with a second tap; 首页 tabs 分类预算 (本周 spent / budget, bar colours,
  剩余 or 超支 · 本月自动) and 最近账单 (10); account detail 本月收 / 支 per currency + 最近账单 (12) + 看分析.
  `Stats.swift` — 本月 / 上月 / 今年, 支出 · 收入 · 结余, caption, 近 6 个月 bars, 支出构成 (top 5 + 其余分类),
  各账户分析 / 各币种账户分析, 分类排行 top 5; one currency account (or a card with only one) shows in that
  account's currency with 当前余额 (user decision), otherwise the display currency. `FinanceExport.swift` — 本月 /
  近 30 天 / 近 6 个月 / 全部数据 / 自定义; 账单明细 CSV (BOM, Chinese headers, 支出 / 收入, 「冰箱 + 厨柜」) and JSON
  `prp_dollar_bills`; 分类报表 by week (Monday start, ≤ 92 days) or month, CSV and JSON `prp_dollar_report`; JSON has
  schemaVersion 1, period, displayCurrency, rates; preview. App: `Features/Finance/BillViews.swift` (账单, 统计, home
  tabs, scope picker, 筛选, 账单详情, Export page opened from the 钱袋 tile or 账户 → 设置 → 导出; the file goes to
  the share sheet). The add-account form's start date now defaults to the app's today. Verification: PRPFinance
  `swift test` **70 passed**; PRPHealth **157 passed**; UI test `testBillsStatsExport` passed; `testRecordPanel`,
  `testRecordPanelShortScreen`, `testFinanceCurrencyAndAccount`, `testItemLines`, `testExport`, `testLaunch` re-run
  and passed. Health code untouched.
- **Step 6 — 家当 + 结算 (done).** Rules: `FinanceDomain/Settlement.swift` — window from the day after
  lastCutoff (or the first day of use when never settled) to yesterday; 「已结算到昨天」; never settled shows 「还没有结算
  · 从 11/21 周六开始算」 and on that first day 「明天可以结算」 (user decision); four groups — 入库 (bill lines in range:
  qty +, product spec status, a new spec carries brand / size / note), 冷冻备餐 (Health batches in range: prep item
  + cooked, raw item − raw), 消耗 (logged Health meals via links to 餐食扣 items; prep = grams × average ratio of all
  batches, seed default without one; 适量 not counted), 状态确认 (linked 按产品 items used in meals, one row per
  spec, default current status); unchecked rows skipped, quantities floor at 0, a log per row dated the cutoff,
  Settlement + lastCutoff, an empty settlement just moves the cutoff; 「这天家当已结算 …」 hint when a bill with items
  on a settled day is saved or deleted. `StockPages.swift` — area tiles (count, 补货 N, Soon), tabs with counts,
  item squares (big number + unit, bar with 补货线 mark, status counts), item detail (tags incl. 平均生熟比, 买过的价格
  per 斤 / 个, spec cards with per-100 g price, 最近变动 8), − 手动扣 (全部用完) / ＋ 手动加, spec status buttons and
  ＋ 规格 (name required, same name refused), 物品设置 (same checks as adding, quantity kept) and delete (second tap
  when bills use it). Health is read only (meals + frozenPreps through `healthFeed`). App:
  `Features/Finance/StockViews.swift` (家当首页, 区域页, 物品详情, 结算, dialogs); the item form is shared by 记账 「＋
  新物品」, 家当 「＋ 添加物品」 (then that area and tab) and 物品设置. Verification: PRPFinance `swift test` **86 passed**
  (incl. the Week 1 plan acceptance: 鸡蛋 −6, 燕麦 −210, 备餐鸡 −563 / 米饭 −2050 / 牛肉 −525); PRPHealth **157
  passed**; UI test `testStockSettle` (Log breakfast + egg bill on 11/23 → 明天可以结算 → relaunch 11/24 → 结算 3 条 →
  8 个 → 手动扣 3 → 5 个; ＋ 规格 → 快没了 → 该补货) passed; all earlier Finance UI tests and Health `testDietMeals`,
  `testPrepManualUse`, `testExport`, `testLaunch` re-run and passed (`testRecordPanel` got a wait before 设置 after one
  flaky run). Health code untouched.
- **Health sub-tab scrolling (done, user chose option 1).** Diet (Meals / Prep) and Mine (动作 / 训练 / 饮食 / 食物 / 目标)
  use `SubTabPage` (`PRP/App/PRPApp.swift`): the title and sub-tab buttons stay on top; every sub-tab has its own
  scroll view, created when first opened and kept (hidden, not rebuilt) while switching, so each keeps its own
  position. Also fixed Prep's 「− Use」 button wrapping onto two lines (the 「g」 and 「= … g」 labels no longer shrink).
  Verification: new UI test `testSubTabsScroll` passed; `testTabsScrollAndHistoryFilters`, `testDietMeals`,
  `testPrepManualUse`, `testMineLibrary`, `testMineTrainingHistory`, `testMineFoodsAndGoals`, `testImportIntoEmptyApp`,
  `testStockSettle`, `testLaunch` passed.
- **App icon + large widget (icons/icon_pkg, done).** Icon: `scripts/make_app_icons.swift` draws scheme A from the
  README geometry as full-bleed 1024 PNGs (no corner radius; Any / Dark opaque, Tinted white on transparent) into
  `PRP/Assets.xcassets/AppIcon.appiconset` (single size, Any / Dark / Tinted); compared with the package PNGs inside
  the corners: same apart from anti-aliased edges. Widget: new package `Packages/PRPWidget` — `WidgetModel` (README
  §4 JSON + additions agreed 2026-11-22: `date`, `train.muscles` / `done`, `finance.symbols`, `tomorrow`; README §3
  mood table as `WidgetTheme` with card / btnInk / bar / light paper rules; `WidgetDisplay` text incl. 今天休息,
  已完成, 还没记录, 未设目标, after-midnight switch to `tomorrow`, stale → 「打开 PRP 更新」; `DeepLink`;
  `SharedStore` in App Group `group.com.personal.prp`), `WidgetBuilder` (Health + Finance read only: first unfinished
  session, top-3 muscles + minutes, compact sets 「3 × 10 · 40 kg」; logged meals and day / total target; 今天 / 本周
  in 钱袋's display currency, six latest expenses in their own currency), `WidgetUI` (SwiftUI layout of
  boards/Widget.html; scales down evenly on smaller widgets). Extension target `PRPWidget` (iOS 17, systemLarge,
  links per card) added by `scripts/add_widget_target.py` (idempotent; `sync_project_sources.py` knows PRPWidget).
  App: `PRP/Info.plist` (prp scheme), App Group entitlements, `WidgetSync` rewrites the JSON on Health / Finance /
  mood / weight unit / day changes and reloads timelines only when the content changed; `onOpenURL` → deep links
  wait for the PIN (session link starts or resumes that session). Verification: PRPWidget `swift test` 22 passed
  (renders of 5 moods × light / dark compared with boards/Widget.png, WidgetDark.png, Moods.png); UI test
  `testWidgetDeepLinks` passed; widget.json checked in the simulator's App Group. Adding the widget to a home screen
  is manual. Empty Train / Finance cards keep their full height with 「今天休息」/「还没有支出」 centred (user, 2026-11-22).

## Health edit round (docs/mocks/PRP_UI_Mock_v3_Edit.html, decisions 2026-11-28)

- **Step 1 — run speed km/h + incline (done).** Default run unit km/h when none was picked before (a picked unit is
  kept); with km/h / mph the copy says 速度 (「1 段有计时、没有速度」, 「无速度」) and speed ranges read slow → fast
  (11.0–11.5 km/h). Incline per segment, 0–15 %, decimals allowed: `RunSegment.inclinePct` (plan target, shown as
  「坡度 2%」 in targets and workout cards), `RunSegmentActual.done(…, inclinePct:)` (written only when entered; old
  records decode unchanged), `SegmentDraft.inclinePct` (prefilled from the plan, can be changed or cleared; skipping
  clears it). Running page has 速度 + 坡度 boxes and chips 「Warm-up · 9.4 · 1%」; the segment edit dialog and the
  Finish rows take speed and incline; history detail rows 「05:00 · 6.0 km/h · 1%」 plus 平均坡度 (time-weighted over
  segments with an incline), the history / card line ends 「· 平均坡度 1.8%」; new run variants accept an optional 5th
  column (`Z2 20 11.5 km/h 2%`); import validates `inclinePct` 0–15. Fix found by the UI test: in the Finish dialog a
  row missing a speed no longer rebuilds (and loses focus) when the first valid digit turns the item from Skipped to
  done. Spec updated. Verification: PRPHealth `swift test` 165 passed (8 new); PRPWidget 22 and PRPFinance 86 passed;
  UI test `testRunSessionFinish` (km/h default, incline typed on the page and in Finish, record shows
  「Warm-up 9.4 … 平均坡度 1%」) passed. Also fixed (found by the full run once the device date passed the tests'
  fixed today): a new frozen-prep batch now defaults to the app's today, not the device date, and its Save button
  stays on one line. Full Xcode test run: 32 passed.
- **Step 2 — 整天的饮食计划 (done).** Rules `HealthDomain/DayPlan.swift`: `DayPlanRules.draft` (one section per meal
  session; logged meals read only with their logged items; 不吃 kept), `total` / `summary` (计划合计 incl. logged
  macros vs 当日目标, 「—」 while a quantity is not a number), `save` (rows → planned meal created / updated, emptied
  meal deleted, empty section creates nothing, logged untouched, quantity rules as the meal editor with the meal name in
  the error, no change → 没有改动), `clear` + `clearText` (deletes the day's unlogged meals, keeps logged ones and the
  day target; nil when nothing to clear), `deleteMeal` (logged → 「已记录的餐需先 Undo」). App: Diet Meals row 「这一天的
  计划 · 编辑整天 ↗ · 清空」, unlogged meal cards get 「删除」 (two taps), `Features/Health/DayPlanView.swift` (full-page
  editor with 改当天目标 › opening the day-goal dialog, 删除这餐, ＋ 食材, 清空这一天的计划; confirmation dialog).
  Spec updated. Verification: PRPHealth `swift test` 171 passed (6 new); UI test `testDayPlan` passed.
- **Step 3 — 训练计划的新建 / 编辑 / 删除 (done).** Rules `HealthDomain/PlanEdit.swift`: `PlanEditRules` — `canEdit`
  (planned and not the active session), `draft` / `save` (new or edited session: date today or later, title ≤40, start
  HH:MM, 1–600 min, workouts must match the session type, moved / new session ordered last on its day, removed workouts
  deleted, `editedManually = true`), `delete` (session + its workouts), `picker` (variants grouped by category plus
  supersets of the same type, searchable), `usage`, `form` / `setting(from:)`, `adjustOnlyThis` (copies the variant as
  「name · MM/DD」 for this workout only), `adjustLibrary` (edits the variant; done records unchanged), `adjustSuperset`
  (rounds 1–20, rest 90 or 75–90, only-this copies the superset); `MineRules.addSuperset` (2–6 distinct variants of one
  type) and `updateVariant`. Model: `TrainingSession.editedManually` (optional, no migration). App:
  `Features/Health/PlanEditView.swift` (new-session dialog, full-page session editor with drag reorder via List edit
  mode, exercise picker, adjust dialog with the two separate actions, superset dialog); Train 「＋ 训练」 for today and
  later, card 「编辑」 and 「✎ 手动修改过」; Mine 「＋ 超级组」 and variant 「编辑」. Notes: 「只改这次」 commits at once (stays
  even if the editor is then cancelled); items added in the editor can be adjusted only after Save. Spec updated.
  Verification: PRPHealth `swift test` 180 passed (9 new); PRPWidget 22 and PRPFinance 86 passed; UI test
  `testPlanEdit` passed; full Xcode test run: 34 passed.
- **Step 4 — 餐次设置 (done).** Model: `MealSession` is now an open string id (built-in six keep `wakeup` …
  `dinner`, custom `mt_<n>`; still coded as a plain string, so stored meals decode unchanged); new `MealType
  { id, name, order, hidden?, builtIn? }`, stored as `HealthState.mealTypes` (store meta key `mealTypes`, no
  migration; empty = the built-in six) and read through `mealTypeList` / `visibleMealTypes` / `mealName` / `mealOrder`
  (missing built-ins are added back; a meal's unknown id shows as a hidden custom type). Rules
  `HealthDomain/MealTypes.swift`: `MealTypeRules.rows / add / rename / setHidden / reorder / delete / short` (names
  1–12, unique ignoring case; built-in not deletable; custom deletable while unused, else only hidden; at least one
  shown). Diet cards, 整天计划 (and its 清空) use the shown types in order; history and the meal editor use the names;
  export adds `mealTypes`; a plan file's meal may use a new 餐次 listed in its `mealTypes` (created on import, or
  filed under an App 餐次 of the same name; unknown without a name → 「未知餐次：x」). Widget: snapshot adds optional
  `mealsShort` (起 / 早 / 午 / 练前 / 练后 / 晚 for unrenamed built-ins, else the first character; README §4 updated);
  older files fall back to the id mapping. App: Diet title 「餐次 ⚙」 → `Features/Health/MealTypesView.swift` (full page,
  drag ≡, rename in place, show switch, 删除 for unused custom, add field; every change saved at once). Spec updated.
  Verification: PRPHealth `swift test` 194 passed (14 new); PRPWidget 23 (1 new) and PRPFinance 86 passed; UI test
  `testMealTypes` passed; full Xcode test run: 35 passed.
- **Step 5 — 导入预览标出手动修改 (done).** Model: `HealthState.manualDietDays` (store meta key `manualDietDays`, no
  migration) with `HealthChanges.manualDietDays` / `clearManualDietDays`; sessions use the step 3 `editedManually`.
  Diet rules mark the day on 编辑整天 save (only with changes), single-meal Save draft, 删除这餐, 清空, 不吃 / 恢复 and
  ＋ 安排 (Log / Undo and day-target edits don't). `HealthImport.preview` adds `manualEdits: ManualEditWarning?` (dates,
  edited planned sessions that will be replaced, marked diet days in the overwritten dates; text 「⚠ 11/23 有手动修改的
  安排（训练 1 次），导入会和其他日期一样被覆盖。」); `changes` still overwrites and clears the markers of the written days.
  App: the warning under 「这些日期的计划将被替换」 and in the 确认导入 alert (which now also opens when only a warning
  exists); the preview also lists 「新餐次：…」 from step 4. Spec updated. Verification: PRPHealth `swift test` 197
  passed (3 new + store round trip of the marker); UI test `testImportIntoEmptyApp` extended (edit 11/23 → warning →
  import → no warning next time) passed.
  Full Xcode test run after step 5: 33 passed, 2 failed with 「Timed out while synthesizing event」 (simulator taps in
  `testItemLines` and `testMineFoodsAndGoals`, code not touched this round); both passed on a re-run. PRPWidget 23
  and PRPFinance 86 passed.

## Yoga / run redesign (docs/mocks/PRP_UI_Mock_v4_YogaRun.html, 2026-11-29)

- **Step 1 — data and rules (done).** Schema 5 (import / export; 4 is refused). Yoga: `TrainingSession.video { url,
  title, durationMin }`, `completed`, `note`, no workouts, not in the library (`YogaRules.video / record / canRecord`;
  完成 counts the video's length, 没做完 none; first record time kept). Run: `RunSegment { name, minutes, minutesMax?,
  speedKmh?, inclinePct?, note? }`; actual `run { durationSec, distanceKm?, speedLog[{atSec, speedKmh, inclinePct?}],
  heartLog[{atSec, bpm}] }`; session `avgHeartRate` / `rpe` removed; `RunDisplayUnit` = km/h / mph;
  `HealthDomain/RunRules.swift` (parsing, heart average / max, plan rows above the timer). Import: yoga needs a YouTube
  video and no workouts, run exactly one run variant, no yoga categories. Store migration 3 deletes old yoga / run
  sessions, workouts, records, an in-progress one, yoga exercises (and supersets using them). Sample files converted
  (20 categories / 20 variants / 17 workouts; three yoga days carry placeholder links). Widget: yoga row = the video,
  run rows = segments.
- **Step 2 — yoga screens (done).** Train card: video line, 「在 YouTube 打开 ↗」, 「记录」 / 「改记录」 (today and earlier);
  `YogaRecordDialog`; editor page takes link / title / minutes; Mine library has no 瑜伽 filter; deep link to a yoga
  session opens its card.
- **Step 3 — run screen (done).** `RunPage`: plan rows (current highlighted, overrun), count-up timer that waits for
  ▶ Start (also after Exit / Resume), 暂停 / 继续 / 结束, 「＋ 速度 / 坡度」「＋ 心率」 stamped at the button press,
  two columns, tap to change / delete (`RunLogDialog`). Finish: timer total, entry counts, typed distance, feel.
- **Step 4 — any order (done).** Today card: one row per session (Start / Resume / 记录 / 「等 S2 结束」 / ✓); session
  cards show 「S2 进行中」 instead of Start.
- **Step 5 — edit past records (done).** `HealthDomain/RecordEdit.swift` (`RecordEditRules.draft / addSet / save`,
  done sessions within 6 weeks); `Features/Health/RecordEditView.swift`; 「编辑记录」 in the history detail.
- Spec updated. Verification: PRPHealth `swift test` 200 passed, PRPWidget 24, PRPFinance 86; full Xcode run 37 passed
  + `testEditRecord` (fixed: keyboard over the list) passed on its own = 38. The timed-set UI tests were replaced: no
  sample session uses timed sets any more (runtime unit tests still cover them).
- **Follow-up (2026-11-29) — yoga without a video; 「用过的视频」 (done).** The video is optional (import, edit page,
  card 「没有视频」 with 「记录」 only; 完成 counts the planned length, or no time without one). The edit page lists the
  videos of earlier yoga sessions (`YogaRules.recentVideos`, newest first, one per YouTube video, max 10) and
  `SessionDraft.use / clearVideo / hasVideo`. No new storage: the list is read from the sessions. Tests: YogaTests
  (testNoVideo, testRecentVideos, testDraftVideo), PlanEditTests, ImportTests, SnapshotBuilderTests, UI `testYoga`.
- **Home → Health 🗑 Clear (2026-11-29, done).** `HealthStore.clearAll()` (one transaction: every Health table, the
  `active` draft and the macroTarget / mealTypes / manualDietDays meta; units and `seededAt` kept, so no re-seed),
  `ClearRules.summary`, `HealthController.clearAll()` (also ends a running training and closes dialogs),
  `Features/Health/ClearHealthView.swift` (two taps; 「先导出」). Finance untouched. Tests: HealthStoreTests.testClearAll,
  ClearTests, UI `testClearHealth`.

## 一念 (Mind) (docs/mocks/PRP_UI_Mock_v5_Mind.html, 2026-11-29)

- **Package `Packages/PRPMind` (done).** `MindModel` (MindMood, MindEntry, MindState, MindChanges), `MindDomain`
  (`MindRules`: seed of the 5 old Home moods, record / save / delete, today's mood, Home card 「今 21:40」, days on the
  page, own moods: add / edit / hide / delete-if-unused / reorder, max 20; legacy import; `MindDate`), `MindStore`
  (own `prp-mind.sqlite`: moods, entries, meta). Registered in PRP.xcodeproj as a local package (like PRPFinance).
- **App (done).** `Application/MindController.swift`; `Features/Mind/MindViews.swift` (MoodRow, MindTile, QuickMoodSheet,
  MindPage, EntryEditorSheet, MoodsPage, MoodDialog). Home: a tap on a mood records it now and opens the sheet
  (change mood / a line / 「删掉这条」); the highlight and the App theme follow today's latest record (own moods → calm);
  the 一念 card shows the newest 3. Old `mood_entries` days are imported once (`HomeService.legacyMoods`) and no longer
  written. Route "Mind" (‹ Home · 一念).
- Tests: PRPMind 10 (`swift test`), PRPTests.HomeTests (legacy read), UI `testMindHome`, `testMindPage`,
  `testPINAndMoodPersist` (now via 一念).
- **Mood colours (2026-11-29, done).** 20 colour sets (mock v5 §7): `MindRules.palettes` / `themeId`, `MindMood.color`
  (own moods; default 雾青 / mist; older own moods → calm), `Theme(palette:)` with the 20 tables, colour dots in
  「新心情 / 编辑」. The widget still knows only the 5 built-in sets (own moods → calm there). Tests: MindTests.testColors,
  UI `testMindPage`.

## 家当 areas (docs/mocks/PRP_UI_Mock_v6_Stock_Areas.html, 2026-11-29)

- **Done.** `AreaId` is now an open string id (`.fridge` … kept); `StockArea` + `FinanceState.stockAreas / stockArea /
  areaName`; `FinanceDomain/StockAreas.swift` (save / setHidden / delete / reorder, 18 icons, max 12); FinanceStore
  migration 2 (`stock_areas`); every built-in area usable (no Soon); 记一笔 picker = visible areas with items; item form
  = all visible areas; names in bills / export from the area list. App: 「＋ 新区域」 tile, 「区域 ⚙」
  (`StockAreasPage`, full-screen), 「编辑」 on the area page, `AreaFormDialog`, Home Finance block icons (≤ 8, +N).
- Tests: StockAreaTests (3), FinanceStoreTests.testAreas, SettlementTests (no Soon), UI `testStockAreas`.

## 跑步动作 (2026-11-29, fix)

- A 跑步 exercise has no 目标肌群 / PR (hidden in the dialog; not saved); its variants are 跑步分段 only, a 力量 one gets
  组数 · 次数 or 计时 (`MineRules.addVariant`: 「跑步动作只能加跑步分段」/「力量动作不能加跑步分段」). After a new exercise is
  saved the dialog stays open with 「＋ 新变体」 open. Tests: MineTests.testRunCategory, UI `testNewRunExercise`.

## Mock v7 — supersets, history, run, saved plans, no Prep (docs/mocks/PRP_UI_Mock_v7_Plans.html, 2026-12-06)

1. **超级组 in 动作库 (done).** `HealthDomain/SupersetLibrary.swift` (rows, members 「每轮 …」, save — exercises fixed once a
   training has a record —, delete only when unused); 动作库 filter 「超级组」 and 「超级组 · N」 under 全部;
   `SupersetEditorDialog`. Rounds = sets in a superset (unchanged rule, now explained in the dialog).
2. **Keyboard (done).** `Platform/KeyboardDismiss.swift`: a tap outside a text field closes the keyboard everywhere.
3. **动作页历史 (done).** `ExerciseHistory` (4 at a time, this variant + the exercise's other variants, tabs only sort the
   loaded cards; fold line); `ExerciseHistoryView` at the bottom of strength / superset / timed pages.
4. **跑步 (done).** Countdown in `ActiveSession.countdown` (set / start / pause / reset / once at 0, paused on Exit and
   restart; alert + background notification); 「上一次」 = `RunRules.lastRun` / `runView` + `LastRunCard` (speed and
   heart lanes, 「上次这个时候」); entry time ranges `SpeedEntry/HeartEntry.fromSec/toSec`, typed at Finish
   (`RunRules.defaultRanges / checkRanges / applyRanges`, `FinishInput.runRanges`, Finish 「每条记录管多久」).
5. **保存变体 / 训练模板 (done).** `TrainSave` (diffs, drafts, save new / update, template draft / save / apply, cards),
   `SaveFlowSheet` after Finish and from 训练历史, 新建训练 cards (`TemplateCardView`); `TrainingDetail` + the new
   训练历史 detail (date block, numbers, set chips, superset round table, run lanes, bottom actions).
6. **饮食模板 (done).** `DietSave` (picks, day / meal / week drafts, save, overwrite note, apply — everything on those
   days replaced, logged meals unlogged); `DietSaveSheet`, Diet 「保存…」/「保存这一周」/「用保存的一周 ›」, 编辑整天
   day cards, meal editor 「用保存的单餐 ›」, 「全部替换？」 alert; meal history by week + redesigned day detail.
7. **一周热量 (done).** `MacroWeek` (draft, save in one go, use total, copy Monday, template save / apply / rename, cards);
   `MacroWeekTable` in Mine → 目标.
8. **Prep removed (done).** Health DB migration 5 drops `frozen_preps` / `frozen_usages`; `PrepRules`, the Prep page and
   `HealthState.frozenPreps / frozenUsages` gone; Finance settlement gets no batches (seed default ratios).
9. **Mine → 模板 (done).** `TemplateList` + `TemplatesTab` / `TemplateEditSheet` (change or delete every saved plan).
- Storage: Health DB migration 4 `templates(id, kind, payload)` (session / meal / day / week / macroWeek; cleared by
  🗑 Clear). Tests: SupersetLibraryTests, ExerciseHistoryTests, RunRangeTests, RunTests (countdown, finish ranges),
  TrainSaveTests, TrainingDetailTests, DietSaveTests, MacroWeekTests, TemplateManageTests, HealthStoreTests (templates,
  migration 5); UI testSupersetLibrary, testTapClosesKeyboard, testExerciseHistoryBlock, testRunCountdownAndLastRun,
  testSaveTrainingTemplate, testDietSaveAndApply, testMacroWeek (+ updated older tests; testPrepManualUse removed).
- **Resume on an earlier day (2026-12-14, done).** A training left in progress on an earlier day shows 「Resume ↗」 on its
  card (`TrainBoard`), opening it like today's Resume; Finish as usual. Resume with no draft left rebuilds it from
  the records (`TrainingRuntime.start`). Tests: TrainBoardTests.testResumeOnAnEarlierDay, UI testResumeEarlierDay.

## Docs reorganised, schema & API page (2026-12-18)

- `docs/` regrouped: `reference/` (new schema & API page), `health/`, `finance/` (specs renamed to `*-schema-spec.md` / `*-implementation-guide.md`), `mocks/` (v1–v7; the base mock is now `PRP_UI_Mock_v1_Base.html`, the V2 one `PRP_UI_Mock_v2_Train_Diet.html`), `seed/` (the three JSON files), `guides/` (DeviceRelease), `archive/` (V1 root docs, BackupRestore, WeeklyWorkflow, ImplementationDecisions, Verification). Index: `docs/README.md`.
- Seed paths were updated in `PRP.xcodeproj` (bundle resources) and in every package test that loads them (`docs/seed`). All references in the specs, the source comments and this file now point at the new paths.
- `docs/reference/PRP_Data_Schema_and_API.html` is generated by `python3 scripts/gen_schema_doc.py`: types and public functions are read from `Packages/*/Sources`, and the hand-written parts are in `scripts/schema_doc_template.html`. It currently covers 102 types and 512 functions.
- Verification: Health 225, Finance 90, Mind 11 and Widget 24 package tests passed; the app build succeeded. The UI test suite was not run.

## 账号 — Supabase login / invite-code register / logout / delete (docs/mocks/PRP_UI_Mock_v8_Auth.html, 2026-12-18)

Decisions: email + password only (no phone, no SMS). Registration needs a one-person, one-use invite code and asks for a name. The App has no password reset and no password change; the admin does both on the admin page. Logging out keeps all the data on the phone. The order at launch is account → PIN → App.

- `Packages/PRPAccount` (new):
  - `AccountDomain`: `AccountSession`, `RegisterForm`, `AccountRules` (code normalising `PRP-XXXX-XX`, field errors, delete confirmation), and `AccountError` with the Chinese messages.
  - `AccountClient`: `SupabaseAccount` calls Supabase REST directly, with no SDK (token password/refresh, logout, the `register` / `delete-account` functions, `profiles`). The token refreshes a minute before it expires. A refresh the server rejects signs the user out; one that fails because there is no network keeps the session, so the App still works offline. `FakeAccount` is the UI-test backend.
  - 21 tests.
- `supabase/`:
  - The migration adds `profiles` (RLS: users read their own row and may update only `name`) and `invite_codes` (no client access).
  - Edge Functions: `register` (claims the code, then creates the user; releases the code if creation fails), `delete-account`, and `admin` (users, setPassword, setName, deleteUser, invites, createInvite, revokeInvite; admins only).
  - `_shared/rules.ts`: 4 Node tests (`node --test supabase/tests`); type-checked with `deno check`.
  - Setup steps: `supabase/README.md`.
- `admin/index.html`: a static admin page (supabase-js from esm.sh). It logs in, lists users (reset password, delete), and lists invite codes (create with a note, copy, revoke unused). Run it with `cd admin && python3 -m http.server 8787`.
- Config: `.env` (`SUPABASE_URL`, `SUPABASE_ANON_KEY`). `python3 scripts/sync_env.py` generates `PRP/Platform/SupabaseEnv.generated.swift` and `admin/config.js`; both are git-ignored, and the script refuses a service/secret key. Without a .env the App builds and the login page says 「App 还没有连上服务器」.
- App:
  - `AccountController` and `AccountViews.swift`: login, register, welcome, the `ProfileCard` at the top of Mine, and the account sheet (rename, logout confirm, delete with 「删除」).
  - `AccountKeychain` stores the session in the Keychain.
  - `RootView → AuthGate` decides between the account pages, the PIN and the App.
  - UI tests (`--ui-test-id`) use `FakeAccount`, signed in as 「测试」, so the existing tests are unchanged. `--ui-signed-out` starts at the login page; the invite code `PRP-TEST-01` works once.
  - The register password fields have no `.newPassword` content type, so iOS does not offer a generated password.
- Verification:
  - Package tests: PRPAccount 21 passed.
  - Node: 4 passed.
  - Build succeeded.
  - UI tests: the new `AccountTests.testRegisterLogoutLoginDelete` passed (it covers register errors, welcome → PIN, rename, logout, wrong and right login, and delete). `testSaveTrainingTemplate`, `testYoga` and `testResumeEarlierDay` were re-run and passed.
  - Not run: the full UI suite, and anything against a real Supabase project (no `.env` yet).

### No PIN (2026-12-18)

- The PIN page is removed: login replaces it, and a signed-in user opens straight into the App.
- Removed code: `LockView`, the header ◈ lock button, `PasscodeStore` (and its unit test), and `AppModel.unlocked` / `hasPIN` / `authenticate`.
- Deep links wait until the user is signed in, then `ShellView.onAppear` follows them.
- An old PIN on a device that had one stays in the Keychain unused.
- UI tests no longer type a PIN. `pin(app)` now only waits for the App to open. `testPINAndMoodPersist` became `testMoodPersists`. `testWidgetDeepLinks` opens links while signed in.
- Supabase check against the real project (read-only calls):
  - `.env` is correct; Auth answers; email login is on; public sign-up is off.
  - The `profiles` / `invite_codes` tables do not exist yet (migration not run).
  - The register / delete-account / admin functions are not deployed yet.

## Health + 一念 in the cloud (2026-12-18)

Decided with the user: no local Health / 一念 database and no sync. Everything is read from and written to Supabase. No sample data for new accounts. Free plan, no test project. The old local Health / 一念 files are deleted, and nothing is moved. 钱袋 / 家当 stay local and are hidden in the first release.

- Database: `supabase/migrations/20261218020000_items.sql`.
  - `items` holds one row per record. `change_log` records each write and who made it.
  - The App's only access is `items_load` / `items_apply`, both `security definer`, using the caller's own id.
- `Packages/PRPCloud` (new; 16 tests):
  - `CloudCore`:
    - `SupabaseItems`, which calls the two functions with the account's token.
    - `FileItems`, a JSON file standing in for the cloud in UI tests.
    - `CloudWriter`, which sends change sets in order. At the first failure it drops the rest and reports once.
  - `HealthCloud` / `MindCloud` convert change sets to rows and rows back to state.
- `PRPAccount`: `accessToken()`. Calls made at the same time share one token refresh (23 tests).
- App:
  - `AppModel.openUser`: after login, it loads Health and 一念 for that account. Logout closes them.
  - `CloudLoadingView`: shows 正在读取…, or the error with 重试 / 退出登录.
  - Old `-health.sqlite` / `-mind.sqlite` are deleted at launch, except in UI tests.
- `HealthController` / `MindController`:
  - A change shows at once and is sent in the background. If sending fails, the App shows an error and reloads.
  - Every foreground reloads.
  - Training:
    - Start and each set work offline. The draft is `DraftFile`, Application Support/drafts/<user>-active.json.
    - 完成 waits for the server. If it fails, the training stays in progress.
    - Import and Clear wait for the server.
- UI tests use `FileItems` (`ui-tests/<id>-cloud.json`) and still get the sample library and plan (`--no-sample` turns it off).
- Admin (local page, function `admin`):
  - 查看 a user's 训练 / 饮食 / 一念 / 修改记录, read only. `admin/summary.js` has 4 Node tests.
  - 停用 / 恢复 a user (Supabase ban).
  - Deleting a user also deletes their data.
- On the real project (2026-12-19), with the user's OK:
  - The migration was applied and `admin` redeployed.
  - Check, run in one transaction and rolled back (no data left behind; items = 0 and change_log = 0 afterwards):
    - As a signed-in user: write, read back, then clear + delete + upsert. The result was correct. Health and 一念 were kept apart. 3 log rows were written.
    - Reading the tables directly was refused, and so was calling the functions while signed out.
  - Signed out: `admin` answers 401, and `items_load` answers an error.
  - Not checked yet: the App on a real phone against the cloud, and the admin 查看 page with real data.
- Verification:
  - Packages: Health 225, Mind 11, Cloud 16, Account 23 (refresh dedupe: run 5× clean).
  - Node: 8.
  - App build OK.
  - UI tests passed: AccountTests, testKilledWhileRunning, testClearHealth, testImportIntoEmptyApp, testStrengthSessionFinish, testExitAndResume, testWidgetDeepLinks, testStockSettle, testDietMeals, testMindPage, testMoodPersists, testFinanceCurrencyAndAccount, testLaunch.
  - `testLaunch` was broken since the login page went in (no `prp.wordmark`). It is fixed: the login page and the loading page now have that identifier.
  - The full UI suite was not run.
- 钱袋 / 家当 hidden on Home (`AppModel.showsFinance`, true only in UI tests). A saved finance tab or the prp://finance link goes to Home.

## TestFlight prep (2026-12-19)

- The user chose internal TestFlight first; App Store (unlisted) later.
- `ITSAppUsesNonExemptEncryption = NO` added to `PRP/Info.plist`.
- The Release build (simulator) succeeded.
- `docs/guides/DeviceRelease.md` rewritten as the TestFlight steps.
- Waiting for the user's Apple Developer Program membership.

## Python backend, step 1 (2026-12-19)

The user decided to move every Health and 一念 rule to a Python (FastAPI) backend. The App keeps only display, simple checks, and the training in progress (timer and draft). Supabase stays for the database and login. Hosting is not chosen yet. Plan: `docs/backend/backend-plan.md`.

- `backend/` (uv, Python 3.12): the Health and 一念 models, `HealthState` / `HealthChanges`, and row ⇄ state conversion.
- Parity: `Packages/PRPCloud` `GoldenRowsTests` writes `backend/tests/golden/rows.json`, which holds 164 rows covering every kind of record. Python reads each row and writes back identical JSON.
- Tests: pytest 175 passed. PRPCloud's Swift tests pass with the new golden test.

### Step 2: data access, login check, first API (2026-12-19)

- `supabase/migrations/20261219000000_backend.sql` adds:
  - `items.version`;
  - `change_log.request_id`, `before` and `response`, with a unique index on (user, request id);
  - `items_apply`, which now adds 1 to the version.
  - **Not applied on Supabase yet. It needs the user's OK.**
  - The tests run it on a local Postgres (pgserver), together with every earlier migration and a stub of Supabase auth.
- `prp_backend/store.py`:
  - `load`;
  - `apply`, in one transaction: the same request id runs once and returns the stored response; rows that are expected at a version are locked and checked, and raise `Conflict` if they changed; then clear / delete / upsert, and a `change_log` row with actor, request id, before, ops and response.
  - `find_request`.
- `prp_backend/auth.py`: checks Supabase ES256 tokens against the project's public keys (JWKS). It checks issuer, audience `authenticated`, role, sub and exp, and refuses HS256 and unknown keys. No secret is needed.
- `prp_backend/mind/state.py`: `MindState` / `MindChanges`. `rows.py` gains `mind_ops` / `mind_load`.
- `prp_backend/api.py` (FastAPI): `GET /v1/me`, `/v1/health/state` and `/v1/mind/state`. Each returns the state, prefs and the version of every row. Without a valid login the answer is 401 `{error, message}`, and every error has that shape.
- Tests: pytest 201 passed.

### Step 3: rules, by module, with Swift-made golden cases (2026-12-19)

How parity is checked:
- A Swift test runs a list of `{call, args}` cases through the real Swift rules, on the golden state as the App loads it, and writes `backend/tests/golden/rules_<module>.json`.
  - A change set is recorded as the rows it writes, a refusal as its message, and anything else as JSON.
  - The harness is `Packages/PRPCloud/Tests/HealthCloudTests/GoldenRules.swift`.
- `backend/tests/test_rules_golden.py` runs the same calls in Python and must get identical results.
- To regenerate: `PRP_WRITE_GOLDEN=1 swift test --filter Golden` in Packages/PRPCloud. Without the variable, the test only checks that the file is up to date.

Done:
- `prp_backend/health/rules/`:
  - `common.py`: Swift-like `Int()` / `Double()` parsing, trimming, half-away rounding, NumberText, and character counts (Swift counts what the user sees as one character).
  - `dates.py`, `fmt.py` (TrainFormat), `run.py` (input boxes), `yoga.py` (video).
  - `library.py` (动作库: categories, variants, supersets, history).
  - `plan_edit.py` (new / edit / delete a session, picker, 调整).
- Golden: `rules_plan_edit.json` holds 215 cases, all equal to Swift.
- App change: `HealthCloud.ops` now writes deletes in sorted order. They were in Set order, which is random between runs; this does no harm in the database but made the golden file unstable.
- Diet:
  - `diet.py`: log, undo, 不吃, ＋安排, editor save, totals, targets, tags, picker groups.
  - `diet_save.py`: save / add back a meal, day or week.
  - `meal_types.py` (餐次), `macro_week.py` (一周热量), `day_plan.py` (编辑整天), `foods.py` (食物 / 目标).
  - Golden `rules_diet.json` has 225 cases on a state prepared by 8 setup steps; all equal to Swift.
- The harness can now run setup steps: Swift applies a few rule calls first and writes the rows they made, and Python applies those rows directly, so both sides start from the same state.
- Split decided: the backend owns every rule that changes data and every calculated value. The App keeps only turning values into page text (DietBoard / TrainBoard cards).
- Training:
  - `training.py`: start, with prefilled drafts; finish from the App's drafts and finish input (statuses, PR, toast); delete record; last best.
  - `record_edit.py` (编辑记录).
  - `yoga.py`: record, recent videos.
  - `run.py`: clock, countdown and range rules.
  - `train_save.py`: variant diffs and save, training templates (save / apply / open), and opening diet templates.
  - `library.py`: the superset library.
  - Golden `rules_train.json` has 169 cases, including a new PR, run ranges and lb / mph. All equal to Swift.
  - The App sends finish data in its own `DraftRecord` / `FinishInput` JSON; the backend reads that format.
- Import / export:
  - `prp_backend/health/exchange.py`: parse (every field check and message), preview, the writes for 「确认导入」, first-launch seed, the prp_records export and its summary, and the import / export date ranges.
  - Golden `rules_exchange.json` has 94 cases:
    - the seed files on an empty state and on the golden state;
    - library conflicts, with and without overwrite;
    - a plan with new 餐次, re-dated sessions, slots taken by kept training, an edited-by-hand warning and the total target;
    - every refusal message;
    - 4 export ranges.
  - All equal to Swift. The 2 MB limit case stores only the padding length, so the golden file stays at about 0.5 MB.
- 一念:
  - `prp_backend/mind/rules.py`: record, draft, save, delete, today's mood, the Home card rows, the page's day groups, the mood colour, the mood list (save / hide / delete / reorder), seed, the old Home mood upgrade, and the date helpers (record's own time zone).
  - Golden `rules_mind.json` (`GoldenMindTests.swift`) holds its own state: own moods, a hidden one, a mood that is gone, records across days, years and time zones, and two records at the same time. It has 96 cases. All equal to Swift.
- History views:
  - `prp_backend/health/rules/history.py` covers:
    - exercise page history (cards and the folded line);
    - a training's detail;
    - a run's 「上一次」 and 「上次这个时候」;
    - Mine → 训练历史, the session detail, 饮食历史 and the day detail;
    - the history date range (presets, custom, clamped to 6 weeks).
  - Golden `rules_history.json` (`GoldenHistoryTests.swift`) has 194 cases. Its state is built from the training setup, three more finished trainings and the diet setup, and it covers kg / lb, km/h / mph and other time zones. All equal to Swift.
- Tests: pytest 1242 passed. PRPCloud Swift: 23 passed.

### Step 4: write API (2026-12-19)

- One write path for every route: `prp_backend/api_write.py` (`Writer.run`), on top of `Store.command`.
  - Writes of one user to one module run one at a time (a Postgres advisory lock). The rule runs on rows read inside the same transaction.
  - `Idempotency-Key`: the same key runs once, and a repeat returns the first answer (`replayed: true`). The same key with another request gets `422 idempotency_key_reused`.
  - `expect: {"kind/id": version}` in the body: if a row changed in between, the answer is 409 and nothing is written. `?dryRun=true` returns the answer plus the rows `before`, and saves nothing.
  - `X-PRP-Actor` (user / ai) and the request id go into change_log, with the rows before and the answer.
  - `X-Time-Zone` (default Asia/Tokyo) sets 「今天」 and the time stamps.
  - A change that writes a row exactly as it is gets dropped, so versions only move on real changes.
  - Errors:
    - `refused` (the rule's 中文 message);
    - `invalid_file` (import, with `missing` / `ids`);
    - `invalid_input`;
    - `conflict`.
  - Unknown body fields are refused.
- Routes (OpenAPI, with Chinese summaries and descriptions):
  - Health:
    - `POST /v1/health/sessions`, `PUT` and `DELETE /v1/health/sessions/{id}`, and `POST …/{id}/duration`;
    - `PUT /v1/health/meals/{id}`, plus `POST …/log`, `/undo`, `/skip` and `/replace-ingredient`;
    - `POST /v1/health/import` (dryRun = preview), `GET /v1/health/export`.
  - 一念:
    - `POST /v1/mind/seed`;
    - entries: `POST`, `PUT` and `DELETE`;
    - moods: `POST`, `PUT` and `DELETE`, plus `/hidden` and `PUT /v1/mind/moods/order`.
- The acceptance scenario 「把明天的训练改成 30 分钟，晚餐换成不含牛肉的」 works through the API as two calls marked `ai` (test `test_tomorrows_training_to_30_minutes_and_dinner_without_beef`).
- All of this is tested on the local Postgres; nothing was changed on Supabase. The migration `20261219000000_backend.sql` (version column, request id, before / response in change_log) must be applied before this runs against the cloud, and that needs the user's OK.
- Tests: pytest 1264 passed. PRPCloud Swift: 23 passed.

#### Step 4b: the other Health write routes (2026-12-19)

- Drafts the App edits come from a `GET` and go back as they are. Where the URL names the thing (date, monday, id), the body may leave it out; if it gives it, it must match (`invalid_input` otherwise).
- The rule gets the user's display units (`meta/unit`, `meta/runUnit`) as `now.format`; read routes use `Writer.read(user, tz)`.
- Forms are a union told apart by `kind`: `setsReps`, `timed`, `runRows` (adjusting a run: one row per existing segment), `runLines` (a new run variant). A `GET` returns them filled in.
- `api_diet.py` (tag Health · 饮食):
  - `POST /v1/health/meals/arrange`, `DELETE /v1/health/meals/{id}`;
  - `GET`, `PUT` and `DELETE /v1/health/days/{date}/plan`;
  - meal types: `POST /v1/health/meal-types`, `PUT …/order`, `PUT …/{id}`, `POST …/{id}/hidden`, `DELETE …/{id}`;
  - foods: `POST`, `PUT` and `DELETE /v1/health/foods`;
  - targets: `PUT /v1/health/targets/total`, `PUT` and `DELETE /v1/health/targets/days/{date}`;
  - one week of targets: `GET` and `PUT /v1/health/macro-weeks/{monday}`, and macro-week templates (`POST`, `/apply`, `PUT`, `DELETE`);
  - saved diet: `GET /v1/health/diet-templates/draft` and `/{id}`, `POST` (with an id = change), `/{id}/apply`, `DELETE`.
- `api_library.py` (tag Health · 动作库):
  - `GET` and `POST /v1/health/workouts/{id}/adjust` (`scope` thisOnly / library), and `POST …/superset`;
  - categories: `POST`, `PUT` and `DELETE`;
  - variants: `POST /v1/health/categories/{id}/variants`, `GET /v1/health/variants/{id}/form`, `PUT`, `DELETE`;
  - supersets: `POST`, `GET`, `PUT` and `DELETE`.
- `api_training.py` (tag Health · 训练):
  - `POST /v1/health/sessions/{id}/start` returns the pages and prefilled drafts; `POST …/finish` takes the drafts back (typed: strength / timed / run);
  - record: `GET`, `PUT` and `DELETE …/record`, plus `POST …/record/add-set` (returns the draft only, saves nothing);
  - yoga: `POST …/yoga`;
  - save as variant: `GET /v1/health/workouts/{id}/save-variant`, `POST /v1/health/variants/from-record`;
  - saved trainings: `GET /v1/health/session-templates/draft?session&replace=old:new` and `/{id}`, `POST` (with an id = change), `/{id}/apply`, `DELETE`.
- What stays in the App: the timer, the pages and drafts while training, and 「保存并退出」 (the session stays in progress).
- Tests: pytest 1285 passed (test_api_diet 6, test_api_library 8, test_api_training 7). 58 API paths.

#### Step 4c: read routes for computed values (2026-12-19)

- `api_read.py`: each route runs the ported rule on the user's state, with their display units and 「今天」 from `X-Time-Zone`. The `POST` routes here compute from a draft being edited and save nothing.
  - Diet:
    - `GET /v1/health/days/{date}/diet` (meals, planned / logged totals, target);
    - `GET /v1/health/foods?category&tag&q`, `GET /v1/health/food-picker`, `GET /v1/health/meal-types`;
    - `GET /v1/health/targets/week?start`, `POST /v1/health/targets/preview` (valid, hint, split);
    - `POST /v1/health/days/{date}/plan/total`, `GET …/plan/clear-text`, `GET …/meal-picks`, `GET /v1/health/days/overwrite-note?date=…`;
    - `POST /v1/health/macro-weeks/{monday}/preview` (useTotal / copyMonday, with row warnings), `POST /v1/health/diet-templates/total`.
  - 动作库: `GET /v1/health/library?type&q`, `/supersets?q`, `/superset-members?ids=…`, `/variants/{id}/history` (plus plannedUses), `/plan-picker?type&q`, `/yoga/videos`.
  - Training: `GET /v1/health/sessions/{id}/detail`, `…/diffs`; `GET /v1/health/exercises/{id}/history` (paged), `…/history/fold`, `…/last-run`, `…/last-best`.
  - History:
    - `GET /v1/health/history/training` and `/meals`, with `preset` (last7 / 14 / 28 / 42) or `from` / `to`, and the range returned with its note;
    - `GET /v1/health/history/sessions/{id}`, `GET /v1/health/history/meals/{date}`.
- Tests compare each answer with the rule's own output on the same state (test_api_read 5). pytest 1290 passed. 83 paths, 106 operations.
- `20261219000000_backend.sql` was applied on Supabase by the user (2026-12-19). A read-only check confirmed it:
  - `items.version` exists, and all 56 rows have version 1;
  - the `change_log` columns `request_id`, `before` and `response` exist;
  - the unique index `change_log_request` exists;
  - `items_apply` now bumps the version.
- Hosting: Fly.io Tokyo (`nrt`). The user deployed the app `prp-api-utechia` (https://prp-api-utechia.fly.dev) on one machine, 2026-12-19.
  - `/healthz` answered ok, and a call without a login got 401.
  - `/healthz/db` (logs in as prp_backend, returns no data and no error details) was added after the first deploy.
  - The first try failed on a wrong password. After the user reset it, `/healthz/db` returned `{"ok":true,"db":true}`: the backend reaches Supabase through the session pooler as prp_backend.
  - `backend/Dockerfile`, `backend/.dockerignore` and `backend/fly.toml` are in place: 512 MB, stops when idle, `/healthz` check.
  - Entry point: `uvicorn --factory prp_backend.server:build`. It reads `SUPABASE_URL` and `DATABASE_URL` from the environment (Fly secrets) and names any that are missing.
- Migration `20261219010000_backend_role.sql` adds the database login `prp_backend`:
  - it can read and write `items` and add to `change_log`;
  - it cannot touch profiles, invite codes, auth, or the schema;
  - the App roles are unchanged.
  - The user applies it and sets the password in the SQL editor; the password goes only into Fly secrets.
  - Tested in `tests/test_deploy.py` (10 tests). pytest 1300 passed.
- The App switches from writing Supabase directly to calling this API after the first deploy.
- The admin page (localhost:8787) will be done later:
  - viewing a user's data will move to Python admin read routes;
  - account and invite management stays in the `admin` Edge Function.
- Later: MCP tools / agent on top of these routes.

### Step 5: the App goes through the backend (2026-12-19)

- Phase 1, done: every Health and 一念 read and write of the App goes through the backend instead of Supabase's `items_load` / `items_apply`.
  - Backend (`api_rows.py`): `GET /v1/{module}/rows` (rows as stored, plus version) and `POST /v1/{module}/ops` (clear / delete / upsert).
  - Every row written must be one the backend can read (`rows.decode`), and its kind must be known. Payloads are stored exactly as sent.
  - Writes take the usual path: one at a time per user, Idempotency-Key, X-PRP-Actor, change_log. Tests: `test_api_rows.py` (6).
  - App: `BackendItems` (CloudCore) implements `ItemsAPI` with the login token, `X-Time-Zone`, and one Idempotency-Key per change set. Errors map to the same `CloudError`s. Tests: `BackendItemsTests` (5).
  - `PRP_API_URL` in `.env` (not secret) → `SupabaseEnv.apiURL` (`scripts/sync_env.py`). When it is set, `AppModel.itemsAPI()` uses the backend; when it is empty, the App talks to Supabase directly as before. UI tests keep `FileItems`.
  - Checked: the 56 cloud rows (51 health, 5 mind) all decode in Python (read-only query, no data printed).
  - What stays the same: the App still computes the change with its Swift rules, shows it at once, and sends it in the background. Login, register, account deletion, and the admin page still use Supabase directly.
- Phase 2, later: one action at a time, the App calls the intent routes (the backend runs the rule) and shows the computed values from the read routes. Only then can the Swift rules be removed.
- pytest 1308 passed; PRPCloud Swift 28 passed; App builds.

### Step 6: full stack — the App does UI only (decided 2026-12-19)

The user decided:
- App = UI, text, inputs, and the training in progress (timer, pages, drafts).
- Backend = every rule and every computed value.
- Supabase = database and Auth.
- Everything is switched in one go, done by me step by step; the user tests afterwards.
- Swift tests are deleted; only Python tests stay.

Plan (each step: backend routes and pytest first, then the App, then a build):
1. **Swift API client** (CloudCore `API`): JSON requests with the login, `X-Time-Zone`, `Idempotency-Key`, and `{error, message}` → the message shown. A write answers the changed rows; the App patches its copy of the rows and decodes the state. Model types (HealthModel / MindModel) stay as plain data.
2. **一念**: MindController calls `/v1/mind/*` intents. A read route `/v1/mind/screen` gives today, recent days and the moods. Then MindDomain and MindStore are deleted.
3. **Health · 饮食**: meals (log / undo / skip / arrange / save / replace), 整天计划, 餐次, foods, targets, 一周热量, saved diet. Computed: day totals and targets, the diet board.
4. **Health · 训练计划**: the session editor, adjust, library (categories / variants / supersets), templates.
5. **Health · 训练进行中**: start / finish (drafts are sent as they are), the summary of the finish dialog, save as variant.
6. **Health · 记录和历史**: record edit, yoga, history pages, exercise history, training detail.
7. **Health · 看板和日历**: port TrainBoard, DietBoard, CalendarWindow and TemplateList to Python (golden cases from Swift first), then add read routes.
8. **Import / export and clear** through the backend.
9. **Widget**: the snapshot comes from a backend route; the widget keeps its cached copy.
10. **Remove**:
    - HealthDomain, HealthExchange, HealthStore, MindDomain and MindStore;
    - HealthCloud ops building, and the Swift rule parts of HealthRuntime (the timer stays);
    - every Swift test except what the App build needs.
    - Golden JSON files stay as frozen Python fixtures.

Progress is logged below as each step finishes.

#### Step 6 progress

- **1. Swift API client: done.** `CloudCore/API.swift`:
  - `get` and `compute` (POST, nothing saved); `post` / `put` / `delete` return `WriteAnswer` (result + changes);
  - `CloudError.refused(中文)` for 404 / 409 / 422; `RowCache` patches a copy of rows from `changes`.
- **2. 一念: done.**
  - Backend: `GET /v1/mind/screen?limit` (today, today's mood and theme, moods with themeId, visible moods, recent, days, hasMoreDays, limits, palettes) and `GET /v1/mind/entries/{id}` (time as ISO in the record's zone). Tests: `test_api_mind_read.py` (3).
  - App: `MindController` sends intents one after another and shows the screen the backend returns; a refusal shows its message.
  - Removed: MindDomain, MindStore, MindCloud, the Mind Swift tests, and the old home-mood code (`LegacyMood`).
  - `MindModel` keeps only the shapes (MindMood, MoodItem, TileRow, EntryRow, DayGroup, MindPalette, MindScreen, EntryDraft, MoodDraft).
  - Golden generator `GoldenRowsTests` now only gives the Health golden state; `rows.json` is a fixed fixture.
- Note: the project has no git. A backup was taken before the deletions (scratchpad `PRP-backup-step6-start.tgz`). One file deleted by mistake (`GoldenRowsTests.swift`) was rebuilt from the session log and checked: the golden files it generates are unchanged.
- **3–9. Health: how it is switched (method, decided 2026-12-19):**
  - `HealthController` keeps `state: HealthState` as plain data. It comes from `GET /v1/health/rows` into a `RowCache`; each write's `changes` patch the cache and the state is decoded again (HealthCloud.load).
  - Every `commit(Rules.x(...))` becomes `perform { api.post/put/delete(intent) }`: writes run one after another, a refusal shows the backend's message, and `done` runs only on success.
  - Drafts the App edits (SessionDraft, DayPlanDraft, RecordDraft, DietTemplateDraft, SessionTemplateDraft, VariantSaveDraft, MacroWeekDraft, …) come from the backend's GET draft routes and go back as they are.
    - Their Swift types get `Codable` with the same field names as the Python dataclasses.
    - The form unions (AdjustForm / VariantForm) use `{"kind": …}`.
    - In `body_of`, an Optional field without a default becomes optional (Swift leaves nil out).
  - Computed values (boards, totals, history, library lists, pickers) come from read routes and are refreshed after writes and when the date changes.
  - What stays in the App:
    - plain display formatting (number text, dates, kg/lb, km/h vs pace);
    - the training in progress (HealthRuntime timer and pages). `start` comes from the backend's drafts; `finish` sends the drafts.
  - At the end the HealthDomain logic is deleted. Its structs become decode-only shapes (module renamed or kept), and the Swift tests are deleted.
- **3–6. Health writes all go through the backend (done 2026-12-19, App builds).**
  - `HealthController` now:
    - takes `rows: ItemsAPI` (BackendItems) and `api: API`;
    - `enqueue` / `perform` run requests one after another, and each write's `changes` patch the `RowCache`;
    - `fetch` / `compute` read drafts.
  - Every action (diet, meal types, plan editing, library, records, yoga, targets, templates, the save flow, start / finish, units) calls a backend route. The six direct `model.commit(Rules…)` calls in MineView became controller calls.
  - Methods that returned Bool now take a `then:` closure.
  - Backend additions:
    - `GET /v1/health/sessions/{id}/draft`;
    - `PUT /v1/health/settings`;
    - `body_of`: an Optional field without a default is optional.
  - Swift drafts are `Codable` (`HealthDomain/FormCoding.swift`: forms as `{"kind":…}`, SetsRepsForm writes nil as null).
  - Contract test `backend/tests/test_app_contract.py` sends the bodies the App builds. 1320 passed.
  - Still local until step 8: import and clear go through `/v1/health/ops`, which the backend checks.
  - The computed views (boards, lists, history) still use the Swift rules on `state`. That is next (step 7).
  - Backup of the old controller: scratchpad `HealthController.before-step6.3.swift`.
- **7a. Pages come from the backend (done 2026-12-19, App builds).**
  - Python `health/rules/board.py` ports CalendarWindow, TrainBoard, DietBoard, TemplateList, TrainSave.cards and MacroWeek.cards.
  - Golden parity: `GoldenBoardTests.swift` writes `rules_board.json` (246 cases), checked by `test_rules_golden_board.py`.
  - Routes (`api_board.py`):
    - `GET /v1/health/pages/train?weekStart&selected&active`: today card, week strip, header, cards, weekSummary, window.
    - `GET /v1/health/pages/diet?weekStart&date`: intake, cards, strip, clearText, canSaveWeek.
    - `GET /v1/health/calendar/step?weekStart&by`;
    - `GET /v1/health/templates`, `GET /v1/health/session-templates`, `GET /v1/health/macro-week-templates`.
  - The Swift board structs are `Codable`; TodayRowAction is `{"kind", "text"}`.
  - HealthController has `trainPage` / `dietPage` / `templatesPage`. They are refreshed by `schedule(...)` after every write and on week / day / running-training changes, and loaded once in `load()`. Templates open via GET.
  - 1570 Python tests pass.
- **7b. Every view reads from the backend (done 2026-12-20, App builds).**
  - `PRP/Features/Health/Remote.swift`:
    - `Remote` (GET; reloads after writes and when the path or query changes);
    - `RemoteMaybe` (shows at once with nil; used for 「上一次」 while training);
    - `RemoteCompute` (POST on a draft, 250 ms after typing stops);
    - the small answer shapes.
  - Switched:
    - MineView: library, supersets, superset editor (members, add menu, `uses` / `recorded` from `GET /supersets/{id}`), variant history, training / meal history, session details, meal day, foods, target hints and split, own-day count, the macro-week table (draft from GET, `useTotal` / `copyMonday` / warnings via `POST …/preview`).
    - SaveFlowView: `plannedUses` comes with the save-variant draft and is not sent back.
    - PlanEditView: recent yoga videos, picker, variant form (`GET /variants/{id}/form`), use count.
    - SessionView: last best, last run.
    - HealthController: `canEdit` comes with the session details; the 「全部替换？」 note comes from `GET /days/overwrite-note`.
  - Backend additions:
    - `GET /supersets/{id}` also gives `uses` and `recorded`;
    - `GET /history/meals` also gives `weeks` (`history.meal_weeks`: by week, average kcal, `canSave`);
    - the two session-detail routes give `canEdit`.
  - Still in the App on purpose: the training-time parse / range helpers (RunRules), `DietRules.defaultQty`, `YogaRules.videoDetail` / `maxNote`, the live kcal hint in the food dialog (P×4 + C×4 + F×9), the history date filter (`HistoryRange`), and plain data lookups on the rows (names, whether a meal exists).
- **8. Import / export / clear through the backend (done 2026-12-20).**
  - Import:
    - the App keeps the file text;
    - `POST /v1/health/import?dryRun=true` gives the preview (asked again when the file, dates or choices change), then the same body without dryRun imports;
    - the preview now has `addedNames`, `addedCount` and `conflictCount`.
  - Export: `GET /v1/health/export` → the file is written as is for the share sheet; the preview lines come from `summary`.
  - Clear: new `GET /v1/health/clear` (summary text) and `POST /v1/health/clear` (all data and diet settings; units stay).
  - `API.dryRun` and `API.data` were added.
- **9. Widget (done 2026-12-20).**
  - `GET /v1/health/widget` gives today's training, today's diet and tomorrow (`health/rules/widget.py`).
  - Golden parity: `GoldenWidgetTests.swift` writes `rules_widget.json` (32 cases), checked by `test_rules_golden_widget.py`.
  - WidgetSync reads it after every write and keeps the last answer when offline. 钱袋 and the mood are still built in the App, because Finance is not on the backend.
  - 1651 Python tests pass, ruff clean.
- **10. Removed (done 2026-12-20, App builds).** Backup first: scratchpad `PRP-backup-step10-start.tgz`, plus the old `project.pbxproj` and `PRP.xcscheme`.
  - Swift tests:
    - all deleted: `PRPTests`, `PRPUITests`, and the `Tests` folders and testTargets of PRPHealth, PRPCloud, PRPWidget, PRPFinance and PRPAccount;
    - the two test targets were removed from the Xcode project and the scheme, and from `scripts/sync_project_sources.py`;
    - the golden JSON files in `backend/tests/golden` are now fixed fixtures (`backend/README.md`).
  - Modules:
    - `HealthExchange` and `HealthStore` were deleted;
    - `HealthCloud` only turns rows into state (no ops building);
    - `ExportRangePreset` and `ImportOptions` moved into the App.
  - HealthDomain (about 4,000 → 1,700 lines). Kept:
    - the data shapes the App decodes;
    - display formatting (TrainFormat, NumberText, HealthDate, DietFormat);
    - the training-time helpers (RunRules, RunRanges, TrainRules for HealthRuntime);
    - small UI defaults (`DietRules.defaultQty`, `MineRules.isCustom`, `TrainSave.typeName`, `YogaRules.videoDetail` / `maxNote`).
  - Deleted: every rule namespace (DayPlanRules, DietBoard, DietSave, ExerciseHistory, MacroWeek, MealTypeRules, MineRules' lists, PlanEditRules, RecordEditRules, TemplateList, TrainBoard, TrainingDetail.make, ClearRules), and CalendarWindow's stepping.
  - HealthRuntime: `finish(at:)`, `deleteRecord` and `lastBest` were deleted. The timer, pages, drafts and finish summary stay.
  - WidgetBuilder: only 钱袋 is left.
  - Finance stays on the phone (it will not go to the cloud), so its Swift tests were restored from the backup the same day (`Packages/PRPFinance/Tests`, 90 tests pass with `swift test`).
  - Also restored the same day: PRPWidget's tests (WidgetModel, WidgetUI, and WidgetBuilder cut to the 钱袋 part, since the Health part now comes from `GET /v1/health/widget`; 17 tests pass) and PRPAccount's tests (23 pass). Run each with `swift test` in the package folder.
  - 1651 Python tests pass, ruff clean.
- **Before testing:**
  - Redeploy the backend: `cd ~/Documents/Dev/PRP/backend && fly deploy -a prp-api-utechia --ha=false`. New routes since the last deploy: pages, widget, clear, form, overwrite-note, and others.
  - Then test the App. The project has no git; `git init` is suggested before the next round of changes.

## AI 提议 → 用户确认 (2026-12-25, in progress)

Decided with the user: the AI (MCP) never writes. It proposes writes; proposals wait in a Supabase table per area
(训练 / 饮食 / 营养目标 / 一念); in the App each area is one combined change that the user approves or rejects as a
whole. On approve with changed data → new preview, confirm again. Proposals never expire and are never deleted, only
marked (kept for later training).

State (2026-12-25), all local: the migration is not on Supabase and the backend is not deployed.
- Backend: `agent.py` (areas, replay, preview token), `proposal_text.py` (Chinese before / after lines of each change),
  `api_agent.py` (routes, added by the user), migration `20261225000000_agent_proposals.sql`.
- App: `ProposalsController`, `Features/Proposals/ProposalViews.swift`: Home card above Health / 一念 (one line; its arrow folds out a row
  per area, which opens the page at that area; with no proposal it shows 0 and is disabled), 待确认
  page (approve / reject per area), 账号 → AI 连接 (make / revoke keys). Builds; not yet tried against a live backend.
- MCP: `mcp/` (stdio, 41 tools; every change is a proposal). See `mcp/README.md`.

The 4 open issues in `api_agent.py` (parallel proposals timing out, a repeated refused proposal answering 200, a reused
Idempotency-Key, a malformed token id) are fixed (2026-12-25); all backend tests (1684) and MCP tests (2) pass.

Admin page 「AI 记录」 (2026-12-25): user → 查看 → AI 记录, read only. `admin/ai.js` turns the proposals and change_log into
records: one per confirmation (rows before and after), one per proposal otherwise. Edge Function `admin` has the action
`proposals`; migration `20261225010000_admin_ai_records.sql` grants the reads. Tests: `supabase/tests/admin_ai.test.ts`,
`backend/tests/test_admin_records.py`. Not live until the migration is run and `admin` is deployed again.

Not stored: `conversation_id` (the column exists, no route field yet).
