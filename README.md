# PRP

Native offline iPhone app using SwiftUI and system SQLite3. The Health module is being rebuilt step by step from `docs/health/health-implementation-guide.md` and `docs/health/health-schema-spec.md` (schema v4). Its rules now live in the Python backend (`backend/`, tests: `cd backend && uv run pytest`); the App only shows what the backend answers, and `Packages/PRPHealth` keeps the data shapes, display formatting and the training timer. Done: data layer + prp_library / prp_plan import, Train page, training runtime, Diet, Mine, export (all six Guide steps). Finance, Mind and Connect are not built yet.

Open **PRP.xcodeproj**, choose the shared **PRP** scheme and an iPhone simulator. Minimum iOS: **16.0**. Proposed stable bundle ID: **com.personal.prp**. No development team or personal signing credentials are checked in.

```sh
xcodebuild -project PRP.xcodeproj -scheme PRP -destination 'platform=iOS Simulator,id=5871D8A5-2D27-4864-9CAA-1A05975201FE' -derivedDataPath .build build
xcodebuild -project PRP.xcodeproj -scheme PRP -destination 'platform=iOS Simulator,id=5871D8A5-2D27-4864-9CAA-1A05975201FE' -derivedDataPath .build -parallel-testing-enabled NO test
```

That destination is the installed iPhone 17 Pro with iOS 26.5. On another Mac use `xcrun simctl list devices available` to select an installed destination. Tested toolchain: Xcode 26.6, Swift 6.3.3. The checked-in project builds without a generator or third-party runtime dependencies. After adding Swift files, register them with `python3 scripts/sync_project_sources.py` (keeps signing settings; `generate_project.py` rebuilds the file from scratch and drops them).

First launch asks you to set and confirm a PIN. The previously exercised default simulator has test PIN `4567`; see `docs/archive/verification/README.md`. On first launch the app imports `docs/seed/PRP_library.json` and `docs/seed/PRP_plan_week1.json` (dates from today on; no past records are generated). Home → Health → Import → 示例 · 库 / 示例 · Week 1 计划 loads the same files; 下载库示例 ↓ / 下载计划示例 ↓ shares them.

- [Docs index](docs/README.md) · [Data schema & API](docs/reference/PRP_Data_Schema_and_API.html) (regenerate: `python3 scripts/gen_schema_doc.py`)
- [Implementation status and exact acceptance results](IMPLEMENTATION_STATUS.md)
- [Contracts, schemas and sample files](Contracts/README.md)
- Legacy (Plan V2, retired by migration 10): [Weekly ChatGPT workflow](docs/archive/v1/WeeklyWorkflow.md), [Backup and restore](docs/archive/v1/BackupRestore.md)
- [Phone installation and release checks](docs/guides/DeviceRelease.md)
- [Implementation decisions](docs/archive/v1/ImplementationDecisions.md)

The V1/V2/v3 contracts in `Contracts/` are kept for reference; the app now imports prp_library / prp_plan schemaVersion 4 (see IMPLEMENTATION_STATUS.md).

Export the Health JSON (Home → Health → Export, prp_records v5) before updating. Keep the same bundle identifier/team and install over the existing app. Do not uninstall to resolve a PIN or database error. Device-only verification is still required; no physical iPhone was connected during implementation.
