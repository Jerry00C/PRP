# Weekly workflow

1. Home → Health tile → **Export** → choose the report dates (default: last 7 days). Mood and personal preferences are optional. Save the report with Files.
2. Give the report, `Contracts/prp_plan.v2.schema.json` and `Contracts/prp_plan.v2.import_rules.md` to ChatGPT along with one of the specialist prompts below. Reports distinguish drafts, actual logs and missing records. Inventory is a snapshot at export, not historical daily stock.
3. Save the resulting complete `prp_plan` JSON file. Home → Health tile → **Import** → choose the dates to import → Next → Choose JSON from Files → Import. Only dates in both your selection and the file are written. If those dates already have training or diet data (including recorded sessions and logged meals), PRP asks before overwriting it. The page shows the file window, the dates that will be imported and exactly what would be overwritten. Nothing is changed until Apply.
4. Keep the same plan_id for revisions. First revision is 1/base_revision 0. Each revision increments both values. Re-export if the base is stale. Re-importing identical normalized content is harmless; changing an existing revision is rejected. Older `schema_version: 1` files still import and are converted to one session per training day.
5. Continue using PRP offline. No ChatGPT account, token, network call or subscription integration exists inside PRP.

The sample plans (`sample_plan.json`, `prp_plan.v2.first_import.example.json`) are **illustrative test fixtures**, not personalized training or dietary advice. Adjust its dates to a future window and its content to your needs. Importing it never creates actual sessions, intake, weight or inventory.

Prompts: `Contracts/TrainingPrompt.md`, `Contracts/NutritionPrompt.md`, `Contracts/CombinedPlanPrompt.md`.

For development, Home → Health tile → **Clear** removes all training and diet data after confirmation (body weight, mood and PIN stay). A database snapshot is saved first.
