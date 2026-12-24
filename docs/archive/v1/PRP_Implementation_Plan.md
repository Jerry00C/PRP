# PRP V1 — Implementation Plan for Codex

Status: implementation handoff; no native implementation is implied by this document.

## 1. Objective and source of truth

Build the approved PRP prototype as a native, offline iPhone app. V1 covers training, diet/meal prep, body weight, mood, and manual JSON exchange with ChatGPT. Preserve the accepted UI and interactions; do not redesign the product.

Read these files before implementation:

1. `PRP_Implementation_Plan.md` — execution order and acceptance gates.
2. `PRP_Architecture_V1.md` — data model, business rules, persistence, and exchange architecture.
3. `PRP_UI_Mock.html` — approved visual and interaction reference.
4. `PRP_V1_Requirements.md` — historical background only; later decisions take priority.

The architecture governs data behavior. The HTML governs visual appearance, subject to explicit behavior in this plan and architecture. Its localStorage, sample data, static statistics, and permissive import code are prototype implementation details, not production requirements. Record any unresolved material conflict before implementing the affected behavior; continue independent work.

## 2. Fixed scope and technical decisions

| Area | V1 decision |
| --- | --- |
| Platform | Native iOS app using SwiftUI; iPhone first |
| Development | Codex in VS Code for editing; Xcode toolchain for build, simulator, signing, and installation |
| Persistence | System SQLite3, one serialized database actor, repositories, explicit SQL migrations |
| Application structure | SwiftUI views → view models → application services → repositories → SQLite |
| AI | Manual JSON exchange with ChatGPT; no in-app LLM network calls |
| Backend | None |
| Identity | One local profile, stable UUID; no remote account |
| Lock | Four-digit local PIN; protected verification material in Keychain |
| Dependencies | Prefer Apple frameworks; no ORM, networking framework, analytics, or package without a concrete need |
| Data updates | Import versioned plans independently of app releases |
| App updates | Same bundle identity; preserve data container; run migrations |
| Future modules | Mind, Finance, Connect placeholders only |

Do not add cloud sync, family sharing, HealthKit, Watch support, payments, embedded chat, or a backend in V1. Do not scrape ChatGPT or use session tokens as an API. Specialist guidance is supplied through separate training/nutrition prompt templates and the user's normal ChatGPT conversation.

## 3. Working rules for Codex

- Inspect repository instructions and existing work before changing files. Preserve unrelated changes.
- Implement real vertical slices, including persistence and tests, rather than disconnected UI screens.
- Keep the existing reference documents and HTML intact. Create implementation files alongside them or under appropriate app folders.
- Use dependency injection for the database, clock, ID generator, and file access where it enables meaningful tests. Avoid a generic framework or custom ORM.
- Keep UI updates on the main actor. Serialize SQLite access and make multi-table changes transactional.
- Store real user data only after explicit user input/import. Demo fixtures belong in previews and tests.
- Never silently recreate a failed database, discard history, invent missing measurements, or report a failed save as successful.
- Complete each acceptance gate before moving on. Maintain `IMPLEMENTATION_STATUS.md` with completed work, exact checks run, blockers, and next steps.
- Make routine implementation decisions autonomously and document them. Ask only when missing information blocks a consequential decision, such as signing identity or incompatible product requirements.
- Do not claim simulator/device verification if only static checks were possible. Do not publish, install tooling with elevated permissions, or change signing accounts without authorization.

## 4. Target repository organization

Use folders or Xcode groups with these responsibilities; small types can share files when sensible.

| Location | Responsibility |
| --- | --- |
| `PRP/App` | Entry point, dependency container, root navigation |
| `PRP/DesignSystem` | Theme tokens, typography, spacing, shared controls |
| `PRP/Features/Home` | Mood, module tiles, health summary |
| `PRP/Features/Training` | Overview, date selector, exercise session |
| `PRP/Features/Diet` | Meals, ingredients, dinner, prep inventory |
| `PRP/Features/Body` | Weight entry, chart, history |
| `PRP/Features/Exchange` | Import preview, export, backup, restore |
| `PRP/Domain` | Models, value types, deterministic calculations |
| `PRP/Application` | Training, meal, plan, inventory, report, backup services |
| `PRP/Data` | SQLite connection, migrations, repositories |
| `PRP/Platform` | Keychain, Files integration, optional rest notifications |
| `Contracts` | JSON schemas, complete examples, specialist prompts |
| `PRPTests` | Domain, SQLite integration, import/export, migration tests |
| `PRPUITests` | Critical navigation and lifecycle flows |
| `docs` | Setup, device release checklist, implementation decisions |

A checked-in Xcode project with a shared app scheme and test targets is required. If generation tooling is used, include its configuration and reproducible instructions; do not leave the project dependent on an undocumented local generator.

## 5. Phase 0 — Inspect and establish a buildable project

**Tasks**

1. Read project instructions and all reference files. Inspect git state and any existing implementation.
2. Inspect installed Xcode, Swift, available simulator runtimes, and existing project configuration. Record the versions actually available.
3. Choose and record the minimum iOS deployment target based on supported APIs and the user's device compatibility. Do not upgrade tools or require a newer OS merely to use the latest API.
4. Create the app project, shared scheme, unit-test target, and UI-test target. Use a stable proposed bundle identifier; leave personal signing credentials out of source control.
5. Add a minimal launch screen/root view and README with build/test instructions.
6. Build for an available simulator and run a smoke test. A missing Apple development team must not block simulator development.

**Acceptance gate**

A clean checkout can open in Xcode and build the app for an installed simulator. Report the real command, destination, and result. If the host cannot run Xcode, explicitly record this blocker and continue only work that can be meaningfully validated without it.

## 6. Phase 1 — Domain and persistent storage foundation

**Tasks**

1. Implement typed identifiers, local calendar date/timezone handling, clock injection, and quantity value types.
2. Use canonical integer milligrams for training/body mass. Convert kg/lb at input/display boundaries using Decimal arithmetic and documented rounding. Do not repeatedly convert rounded display values back into storage when toggling units.
3. Represent food quantities with integer thousandths and an explicit unit (`g`, `ml`, `piece`). Keep nutrient basis, raw/cooked state, and unknown values explicit. Use fixed-point or Decimal nutrient arithmetic with documented serialization; round only at display/export boundaries.
4. Open SQLite in Application Support using FileManager. Enable and verify foreign keys, WAL, busy timeout, and the durability settings specified in the architecture.
5. Implement prepared statements, transactions, migration tracking, error mapping, and repositories. Close handles safely during restore.
6. Add profile/settings/catalog/plan tables, then introduce feature-specific tables through ordered migrations as each phase needs them. Follow the architecture's relationships, uniqueness constraints, immutable snapshots, and archive semantics.
7. Introduce a consistent SQLite snapshot backup facility before any migration that can alter existing user data. Never copy only a live WAL database's main file.
8. Add migration and database fixtures that can be reused by later phases.

**Acceptance gate**

- Records persist after closing/reopening the database.
- Foreign keys and uniqueness constraints reject invalid writes.
- A failing transaction leaves no partial change.
- Conversion tests cover kg → lb → kg, fractional inputs, and repeated toggling without accumulated drift.
- Date handling covers midnight boundaries and timezone changes without shifting previously recorded business dates.
- Database failure produces a recoverable error, not deletion or reseeding.

## 7. Phase 2 — App shell, PIN, themes, and Home

**Tasks**

1. Build the minimalist PRP lock screen with four square input positions. No visible “Passcode” label.
2. Provide first-run PIN setup, then local verification through Keychain. The prototype's `1234` is test/demo data only. PIN reset must not silently delete or unlock protected data; document the supported reset/recovery behavior.
3. Build persistent Home / Train / Diet / Body tab navigation for overview screens.
4. Implement daily mood selection with Chinese text and persistent theme tokens. Home begins with the mood section, followed by Health / Mind / Finance / Connect tiles.
5. Put Import/Export controls above Health and the health/training summary beneath it. Do not recreate the removed lower Training/Intake/Weight dashboard.
6. Add empty states for unconfigured plans, missing history, and empty inventory.
7. Use accessible touch targets, semantic labels, readable contrast, and layouts that survive larger text sizes. Avoid paired Chinese/English labels everywhere; use selective language as in the reference.

**Acceptance gate**

PIN flow, tabs, selected mood, and theme survive relaunch. The Home layout matches the approved reference. Future modules remain clearly inactive. No sample health measurements appear as real records.

## 8. Phase 3 — Training end to end

**Tasks**

1. Implement date-driven N-day cycles with an anchor date, rest days, and stable scheduled-workout slots. Generate a bounded future horizon. A missed day must not automatically shift the entire plan.
2. Build the Train overview: today's session at the top, Start/Resume control, horizontal date selector with week navigation, and concise selected-day exercise summary.
3. Starting a session transactionally snapshots its exercise order, targets, weight basis, and set prescriptions. Later plan imports cannot modify this session snapshot.
4. Present the session full screen with one exercise per page and no bottom tabs. Include elapsed duration, set inputs, target reps/weight, actual reps/weight, completion, previous result, maximum result, and rest countdown.
5. Support kg/lb switching across recommendations, history, and entered values. Record whether load means total weight, one dumbbell, or another supported basis; do not combine incompatible records into one PR.
6. Persist edited set values and progress. Prevent lost updates during rapid edits/navigation.
7. No Pause control. Only the final exercise page has Finish. Earlier pages have Next. Finish must not mark incomplete sets as completed; preserve their actual status.
8. Confirm deliberate session exit, retain progress, close the active timing segment, and offer Resume. Cover close button and interactive dismissal. Backgrounding is not deliberate exit: calculate elapsed time and rest deadlines from persisted timestamps rather than a continuously running background timer.
9. Finish transactionally commits session completion and the scheduled-workout state. The overview changes to a coloured Finished card and no duplicate Start action.
10. Derive Last and Max from eligible, non-voided actual sets in prior finished sessions, with stable exercise identity and compatible load basis. Incomplete sessions are retained but excluded from these default comparisons. Define the displayed Max as the highest recorded load with its reps/date, not an inferred one-rep max.

**Acceptance gate**

- Full session, confirmed exit/resume, background/foreground, and relaunch recovery work.
- Only one unfinished session exists per profile; repeated Start/Finish taps are idempotent.
- Finish is unavailable before the final exercise and never fabricates completed sets.
- Completed state persists and appears on the correct date.
- Previous/maximum history and unit conversions are verified against known fixtures.
- A plan revision cannot change a started or completed session.

## 9. Phase 4 — Diet, meal prep, and inventory

**Tasks**

1. Build Meals / Prep views. Display Breakfast, Lunch, Pre-workout, and Post-workout as separate editable meal cards.
2. Preserve distinct layers: template → daily draft → logged intake snapshot. Editing a draft must not change historical intake or inventory until Log/Update Log.
3. Give cards clear hierarchy: small time, larger meal title, small status badge, aligned ingredients/quantities, emphasized calorie total.
4. Implement Save Draft, Log, Update Log, and Undo behavior through services. UI labels may be simplified while preserving these distinct actions.
5. Implement a single Dinner section. Its planning budget equals the daily target minus the first four meals, using logged values where available and drafts otherwise. Separately calculate actual remaining intake from all logged meals, including Dinner.
6. Recompute energy and macro budgets whenever their inputs change. Show negative overage and unknown nutrition honestly. Do not overwrite a user-edited Dinner draft when earlier meals change.
7. Offer a simple deterministic dinner suggestion using known foods and quantities. Make it editable and label it as a suggestion; no AI call is needed.
8. Record prep batches, cooked yield, recipe ingredients including oil, storage/expiry metadata where available, and quantity remaining. Distinguish raw grocery quantities from cooked intake quantities.
9. Allocate consumed portions across batches, suggesting earliest expiry first where known. Allow explicit external/non-inventory food intake.
10. Log/update/undo intake and associated inventory movements in one transaction. Use unique operation IDs so retries cannot double-decrement stock. Reverse the exact original allocations when undoing or replacing an intake.

**Acceptance gate**

- Changing eggs from two to three updates the draft nutrition and Dinner budget.
- Draft edits do not consume stock; Log does; Undo reverses it exactly.
- Update Log removes the old effect and applies the new effect atomically.
- Repeated taps/retries cannot duplicate intake or inventory movements.
- Insufficient inventory is resolved explicitly and cannot produce negative stock.
- Portions from multiple batches retain correct provenance.
- Unknown nutrients are not converted into zero values.

## 10. Phase 5 — Body weight and integrated summaries

**Tasks**

1. Add dated weight entry, editing, and deletion with confirmation when appropriate. V1 uses one entry per local date; saving an existing date updates that record.
2. Use canonical mass values with kg/lb presentation. Display real dates on X and numeric weight scale/units on Y. Provide a readable single-point and empty state.
3. Show dated history and derive Home summaries from repositories/services, not duplicated counters.
4. Clearly distinguish days without data from measured zero or completed activity.

**Acceptance gate**

Weight entry, correction, unit changes, chart axes, history, and Home summaries agree after relaunch. Sparse date series preserve real temporal spacing.

## 11. Phase 6 — Plan import and weekly ChatGPT exchange

**Tasks**

1. Finalize versioned contracts for `prp_plan`, `prp_week_report`, and `prp_backup`. Include complete, machine-readable schemas and fixtures; the abbreviated example in the architecture is not a complete valid plan.
2. Document field meaning, units, ID references, date/time formats, optionality, limits, and revision rules. Formal JSON uses snake_case.
3. Implement plan import from Files with correctly scoped file access. Decode into typed input models, then apply structural and business validation. Reject unsupported versions, invalid references, unsupported units, excessive size/nesting/counts, and invalid numeric values before mutation.
4. Use stable plan IDs, revisions, base revisions, normalized content hashes, effective dates, and an explicit replacement window. Same ID/revision/hash is a no-op; different content for the same revision or a stale base revision is a conflict.
5. Show an import preview: effective window, changed training/meals/targets, protected sessions, and affected future drafts. Require Apply for the previewed validated change set. Recheck revision state at commit to prevent applying a stale preview.
6. Apply the entire accepted plan in one transaction. Preserve actual records, started/completed sessions, and historical nutrition snapshots. Resolve future user-draft conflicts explicitly.
7. Export a consistent report snapshot for the last seven local calendar dates, with a selectable previous full week. Include the actual reporting interval/timezone, relevant plan, training sets, intake, weight, mood if selected, data coverage, and point-in-time inventory.
8. Include only relevant user context and no PIN, credentials, or unrelated future-module data. Make missing records explicit.
9. Supply separate training and nutrition guidance prompts plus a combined next-plan prompt. Tell ChatGPT to return the supported plan contract. The user saves that JSON and imports it; the app remains fully usable offline.
10. Document the weekly workflow in `docs/WeeklyWorkflow.md`.

**Acceptance gate**

- A complete fixture imports, previews, applies, and renders correctly.
- Invalid files leave the database unchanged.
- Duplicate imports are harmless; conflicting/stale revisions are clearly rejected.
- Changes affect only the declared future window and cannot overwrite actual history.
- Weekly exports match known database fixtures and the requested date interval.
- Report totals and inventory come from one consistent database snapshot.

## 12. Phase 7 — Backup, restore, upgrade, and device readiness

**Tasks**

1. Export a complete logical backup through Files, retaining identifiers, relationships, units, plan versions, actual history, drafts, and inventory ledger. Exclude PIN verification material and secrets.
2. Restore into a temporary database first. Validate format/version, references, integrity, and business invariants. Present what will be replaced before user confirmation.
3. Close live handles and perform a controlled replacement with rollback protection. Reopen and verify. An interrupted or failed restore must preserve a usable original database.
4. Keep app build version, database schema version, JSON schema version, and plan revision independent.
5. Test an actual prior-schema database upgrade containing training, meals, batches, and body data. Take a consistent database backup before migration; refuse unsupported downgrade or future-schema files.
6. Write `docs/DeviceRelease.md`: opening in Xcode, selecting the user's development team, stable bundle identity, device deployment, backup before update, and reinstall/renewal precautions. Verify current signing requirements in the user's actual Xcode environment rather than assuming permanent free provisioning.
7. Test real-device keyboard entry, dismissal confirmation, background recovery, Files import/export, and replacement installation when device access is available. Clearly mark remaining user-run checks.

**Acceptance gate**

A backup restores into a clean database with equivalent user data. An upgrade preserves all fixture records. Invalid restore and migration failure preserve the original data. Simulator checks pass; device-only limitations are explicitly documented.

## 13. Verification and completion criteria

Use XCTest or the supported native test framework already chosen for the project. Prioritize domain and database behavior; avoid tests that merely duplicate view implementation. Use UI tests for the critical paths only.

| Test group | Required coverage |
| --- | --- |
| Domain | Units, rounding, dates/cycles, budgets, unknown nutrients, PR eligibility |
| SQLite | Transactions, constraints, idempotency, inventory reversal, snapshots |
| Lifecycle | Session resume, elapsed time, rest deadline, confirmed exit, finish |
| Exchange | Valid/invalid schemas, duplicate/conflicting revisions, protected history |
| Recovery | Backup/restore equivalence, migration fixture, failure rollback |
| UI | Lock → Home → Train → session → Finish; meal adjustment; import preview |

Resolve the real project name, scheme, and installed destination, then document working commands. For example, after those identifiers exist:

```sh
xcodebuild -list -project PRP.xcodeproj
xcodebuild -showdestinations -project PRP.xcodeproj -scheme PRP
xcodebuild -project PRP.xcodeproj -scheme PRP -destination 'platform=iOS Simulator,id=<installed-simulator-UDID>' build
xcodebuild -project PRP.xcodeproj -scheme PRP -destination 'platform=iOS Simulator,id=<installed-simulator-UDID>' test
```

Replace the placeholder with an actual destination. A command template is not evidence of a passing test.

V1 is complete when a user can import a plan, complete/resume training, edit and log meals, track prep stock and body weight, export a weekly report, and restore a backup without losing data. The accepted UI must be recognizable, and no core feature may remain an in-memory placeholder.

Final implementation report must include:

- What is implemented and any explicit departures from the reference.
- Exact successful build/test commands and meaningful remaining failures.
- Steps to run on simulator and install on the user's phone.
- Known limitations and any device checks the user still needs to perform.
- Locations of schemas, sample plans, prompts, backups guide, and release guide.

## 14. Ready-to-paste Codex prompt

```text
Implement PRP V1 in this repository as a native iOS app.

First read AGENTS.md if present, PRP_Implementation_Plan.md,
PRP_Architecture_V1.md, and PRP_UI_Mock.html. Follow the implementation
plan in order and preserve the approved minimalist UI. The HTML is a
visual/interaction reference, not production storage or business logic.

Use SwiftUI + system SQLite3 with local persistence. Do not add a backend,
cloud sync, ORM, or in-app LLM API. Weekly plans are versioned JSON imports;
weekly reports and full backups are separate exports.

Inspect the repository and installed Xcode toolchain first. Create a real
buildable Xcode project and shared test scheme if missing. Then implement
the phases as working vertical slices with the specified acceptance gates.
Preserve existing files and unrelated changes. Do not stop after a scaffold
or replace real persistence with mocks.

Maintain IMPLEMENTATION_STATUS.md so another Codex session can resume.
Run the relevant tests and simulator build after each meaningful slice.
Proceed autonomously on routine choices; ask only for genuine blockers.
Never reset user data to solve an error. Do not claim device validation
unless it was actually performed.

Start with Phase 0, then continue through the plan. At the end report
implemented features, exact validation results, remaining blockers, and
how I can open the project in Xcode and install it on my iPhone.
```

For a later Codex session, use: “Read the reference files and IMPLEMENTATION_STATUS.md, inspect the current code and git changes, and continue from the next incomplete acceptance gate. Do not redo completed work.”
