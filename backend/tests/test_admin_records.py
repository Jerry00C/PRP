"""The admin page's 「AI 记录」 (Edge Function `admin`, action `proposals`) reads with the service role: the proposals, the
keys' names and change_log. It cannot change them, nor read a key's hash."""
import json
import os

import psycopg
import pytest

from test_api_agent import DINNER, pending, propose, seeded, token  # noqa: F401  (fixtures)
from test_api_write import client, h, store  # noqa: F401  (fixtures)


@pytest.fixture()
def service(db):
    db.execute("set role service_role")
    yield db
    db.execute("reset role")


def refused(db, sql):
    with pytest.raises(psycopg.errors.InsufficientPrivilege):
        with db.transaction():
            db.execute(sql)


def test_service_role_reads_the_ai_records(client, seeded, db, service):  # noqa: F811
    tok = token(client, seeded, "Mac")["token"]
    propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/skip", {"skipped": True}, note="晚上不吃")
    area = pending(client, seeded)["diet"]
    r = client.post("/v1/proposals/areas/diet/approve", json={"token": area["token"]}, headers=h(seeded))
    assert r.status_code == 200, r.json()
    propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/skip", {"skipped": False}, note="还是吃吧")
    client.post("/v1/proposals/areas/diet/reject", json={"reason": "不饿"}, headers=h(seeded))

    # the same columns as the function reads
    rows = service.execute(
        "select id::text, area, status, method, path, note, message, reason, commit_id::text, created_at::text, "
        "decided_at::text, changes, token_id::text from public.agent_proposals where user_id = %s order by seq desc",
        (seeded,)).fetchall()
    assert [(x[2], x[5], x[7]) for x in rows] == [("rejected", "还是吃吧", "不饿"), ("approved", "晚上不吃", None)]
    names = dict(service.execute("select id::text, name from public.agent_tokens where user_id = %s", (seeded,)).fetchall())
    assert names[rows[0][12]] == "Mac"
    ops, before = service.execute("select ops, before from public.change_log where user_id = %s and request_id = %s",
                                  (seeded, f"proposals:{rows[1][8]}")).fetchone()
    assert DINNER in [x["id"] for x in ops["upsert"]] and DINNER in [x["id"] for x in before]

    refused(service, "select token_hash from public.agent_tokens")
    refused(service, "update public.agent_proposals set status = 'approved'")
    refused(service, "delete from public.agent_proposals")

    if out := os.environ.get("ADMIN_SAMPLE"):                  # sample for looking at the page by hand
        items = service.execute("select module, kind, id, date::text, payload from public.items where user_id = %s", (seeded,)).fetchall()
        keys = "id area status method path note message reason commitId createdAt decidedAt changes".split()
        json.dump({"items": [dict(zip(("module", "kind", "id", "date", "payload"), x)) for x in items],
                   "proposals": [{**dict(zip(keys, x)), "key": names[x[12]]} for x in rows],
                   "commits": [{"commitId": rows[1][8], "ops": ops, "before": before}]}, open(out, "w"), ensure_ascii=False)
