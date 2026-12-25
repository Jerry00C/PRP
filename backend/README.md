# PRP backend (Python / FastAPI)

The plan is in [docs/backend/backend-plan.md](../docs/backend/backend-plan.md). The Health and 一念 rules are moving here from the Swift packages, and the logic stays the same.

```sh
cd backend
uv sync                 # Python 3.12 + dependencies
uv run pytest -q        # tests
```

- `src/prp_backend/health/model.py`, `mind/model.py`: the data model. Its JSON is the same as the Swift App's.
- `src/prp_backend/health/state.py`: `HealthState` / `HealthChanges`, ported from `HealthState.swift`.
- `src/prp_backend/rows.py`: converts between Supabase `items` rows and the models (the same rows as `Packages/PRPCloud`).
- `tests/golden/*.json`: fixed test cases. `rows.json` holds every kind of record as the App stores it; the `rules_*.json` files hold the rules' answers. The Swift tests that once wrote them were deleted on 2026-12-20, so the files no longer change by themselves. When a rule changes on purpose, update the case in the JSON and the code together. The Python tests must read each record and write back the same JSON.

AI integrations create bearer credentials with `POST /v1/agent-tokens`; the secret is returned only once and only its hash is stored. Those credentials can call the read allowlist and submit writes to `POST /v1/proposals`, but cannot write application data directly. A signed-in user reviews each area's combined preview at `GET /v1/proposals` and approves or rejects it with the corresponding `/v1/proposals/areas/{area}/approve` or `/reject` route. `GET /v1/proposals/history` retains decided and refused proposals.
