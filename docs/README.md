# PRP docs

| Folder | What is in it |
| --- | --- |
| [reference/](reference/) | [PRP_Data_Schema_and_API.html](reference/PRP_Data_Schema_and_API.html): the current data schema (tables, types, file formats) and the API (controllers, rules, stores) for Health, Finance, Mind and the widget. It is generated from the Swift sources, so rebuild it after a schema or API change: `python3 scripts/gen_schema_doc.py`. To change the hand-written parts (storage, file formats, change log), edit `scripts/schema_doc_template.html`. |
| [health/](health/) | The Health spec (`health-schema-spec.md`, the source of truth for the rules) and the original implementation guide. |
| [finance/](finance/) | The Finance spec (钱袋 + 家当) and its implementation guide. |
| [mocks/](mocks/) | UI mocks in date order: v1 is the base mock, then v2 Train/Diet, v3 edit, v4 yoga/run, v5 一念, v6 家当 areas, v7 saved plans, v8 账号 (login / register). They show copy and interaction only. |
| [seed/](seed/) | The only seed and test data: `PRP_library.json` and `PRP_plan_week1.json` for Health, `PRP_finance_seed.json` for Finance. The app bundle and the package tests read them from here, so moving or renaming them breaks the build. |
| [../supabase/](../supabase/) | Accounts on Supabase: the migration, the Edge Functions, and the setup steps ([README](../supabase/README.md)). The admin page is [../admin/index.html](../admin/index.html). |
| [guides/](guides/) | How-tos: putting the app on a phone ([DeviceRelease.md](guides/DeviceRelease.md)). |
| [archive/](archive/) | Material from V1 and V2 kept for history: `v1/` (requirements, architecture, implementation plan, decisions, backup and weekly workflow) and `verification/` (old screenshots and test logs). None of it describes the current app. |

The progress log and test results are in [../IMPLEMENTATION_STATUS.md](../IMPLEMENTATION_STATUS.md). The legacy V1/V2 import contracts are in [../Contracts/](../Contracts/).
