"""Data access on Supabase `items` / `change_log` (supabase/migrations). The backend connects as a database role, so
every query filters by the user id taken from the verified login token; nothing here trusts a user id from a request
body.

`apply` runs one change set in one transaction:
1. same `request_id` seen before → nothing is written, the stored response is returned (`replayed`);
2. rows in `expect` must still have the version the caller saw (None = must not exist), else `Conflict`;
3. clear, delete, upsert (a new row gets version 1, a changed one +1);
4. one `change_log` row: actor, request id, the rows as they were before, the change set, the response.
"""
from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Callable

from psycopg.rows import tuple_row
from psycopg.types.json import Jsonb
from psycopg_pool import ConnectionPool

from prp_backend.rows import Ops

Key = tuple[str, str]  # (kind, id)


@dataclass
class StoredRow:
    kind: str
    id: str
    date: str | None
    payload: Any
    version: int


class Conflict(Exception):
    """Rows changed since the caller read them. Nothing was written."""

    def __init__(self, keys: list[Key], current: dict[Key, int | None]):
        super().__init__("这条记录已经被修改过，请重新读取后再改")
        self.keys = keys
        self.current = current


class IdempotencyMismatch(Exception):
    """The Idempotency-Key was already used for a different request."""

    def __init__(self) -> None:
        super().__init__("这个 Idempotency-Key 已经用在另一个请求上了，请换一个")


@dataclass
class CommandResult:
    body: Any
    replayed: bool = False
    dry_run: bool = False


@dataclass
class ApplyResult:
    versions: dict[Key, int] = field(default_factory=dict)  # new version of every row written
    replayed: bool = False
    response: Any = None


class Store:
    def __init__(self, uri: str, min_size: int = 1, max_size: int = 5):
        self.pool = ConnectionPool(uri, min_size=min_size, max_size=max_size, open=True,
                                   kwargs={"autocommit": False, "prepare_threshold": None})

    def close(self) -> None:
        self.pool.close()

    def load(self, user_id: str, module: str) -> list[StoredRow]:
        with self.pool.connection() as c:
            return self.load_from_connection(c, user_id, module)

    @staticmethod
    def load_from_connection(c: Any, user_id: str, module: str) -> list[StoredRow]:
        rows = c.cursor(row_factory=tuple_row).execute(
            "select kind, id, date, payload, version from public.items where user_id = %s and module = %s "
            "order by kind, id", (user_id, module),
        ).fetchall()
        return [StoredRow(*r) for r in rows]

    def find_request(self, user_id: str, request_id: str) -> Any:
        with self.pool.connection() as c:
            r = c.execute("select response from public.change_log where user_id = %s and request_id = %s",
                          (user_id, request_id)).fetchone()
        return r[0] if r else None

    def apply(self, user_id: str, module: str, ops: Ops, *, actor: str, request_id: str | None = None,
              expect: dict[Key, int | None] | None = None, response: Any = None) -> ApplyResult:
        expect = expect or {}
        with self.pool.connection() as c, c.transaction():
            c.row_factory = tuple_row
            c.execute("select pg_advisory_xact_lock(hashtextextended(%s, 0))", (f"write:{user_id}:{module}",))
            if request_id:
                # one request at a time per (user, request id); a repeat returns the first answer
                c.execute("select pg_advisory_xact_lock(hashtextextended(%s, 0))", (f"{user_id}:{request_id}",))
                r = c.execute("select response from public.change_log where user_id = %s and request_id = %s",
                              (user_id, request_id)).fetchone()
                if r:
                    return ApplyResult(replayed=True, response=r[0])
            if ops.is_empty and not expect:
                return ApplyResult(response=response)

            return self._write(c, user_id, module, ops, actor=actor, request_id=request_id, expect=expect,
                               response=lambda versions: response)

    def command(self, user_id: str, module: str, run: Callable[[list[StoredRow]], tuple[Ops, Any]], *, actor: str,
                fingerprint: str, request_id: str | None = None, expect: dict[Key, int | None] | None = None,
                dry_run: bool = False) -> CommandResult:
        """One API write. The user's writes to a module run one at a time; `run` gets the rows read inside this
        transaction and returns (change set, result). A known `request_id` returns the first answer without running
        again (refused when it came with another request). The answer is
        `{result, changes, versions: {"kind/id": version}}`; a dry run writes nothing and adds `before`."""
        with self.pool.connection() as c, c.transaction():
            c.row_factory = tuple_row
            c.execute("select pg_advisory_xact_lock(hashtextextended(%s, 0))", (f"write:{user_id}:{module}",))
            if request_id and not dry_run:
                r = c.execute("select response from public.change_log where user_id = %s and request_id = %s",
                              (user_id, request_id)).fetchone()
                if r:
                    stored = r[0] or {}
                    if stored.get("fingerprint", fingerprint) != fingerprint:
                        raise IdempotencyMismatch()
                    return CommandResult(body=stored.get("body"), replayed=True)
            rows = [StoredRow(*x) for x in c.execute(
                "select kind, id, date, payload, version from public.items where user_id = %s and module = %s "
                "order by kind, id", (user_id, module)).fetchall()]
            ops, result = run(rows)
            body: dict[str, Any] = {"result": result, "changes": ops.json()}
            if dry_run:
                touched = set(ops.delete) | {(r.kind, r.id) for r in ops.upsert}
                body["versions"] = {}
                body["before"] = [{"kind": r.kind, "id": r.id, "payload": r.payload, "version": r.version} for r in rows
                                  if (r.kind, r.id) in touched or r.kind in ops.clear]
                current = {(r.kind, r.id): r.version for r in rows}
                changed = sorted(k for k, v in (expect or {}).items() if current.get(k) != v)
                if changed:
                    raise Conflict(changed, {k: current.get(k) for k in changed})
                return CommandResult(body=body, dry_run=True)

            def answer(versions: dict[Key, int]) -> dict[str, Any]:
                body["versions"] = {f"{k}/{i}": v for (k, i), v in sorted(versions.items())}
                return {"fingerprint": fingerprint, "body": body}
            self._write(c, user_id, module, ops, actor=actor, request_id=request_id, expect=expect or {}, response=answer)
            return CommandResult(body=body)

    def _write(self, c, user_id: str, module: str, ops: Ops, *, actor: str, request_id: str | None,
               expect: dict[Key, int | None], response: Callable[[dict[Key, int]], Any]) -> ApplyResult:
        keys = set(expect) | set(ops.delete) | {(r.kind, r.id) for r in ops.upsert}
        current = self._lock(c, user_id, module, keys, ops.clear)
        changed = [k for k, v in expect.items() if (current[k][1] if k in current else None) != v]
        if changed:
            raise Conflict(sorted(changed), {k: current[k][1] if k in current else None for k in changed})

        touched = set(ops.delete) | {(r.kind, r.id) for r in ops.upsert} | {k for k in current if k[0] in ops.clear}
        before = [{"kind": k, "id": i, "payload": current[(k, i)][0], "version": current[(k, i)][1]}
                  for (k, i) in sorted(touched) if (k, i) in current]

        if ops.clear:
            c.execute("delete from public.items where user_id = %s and module = %s and kind = any(%s)",
                      (user_id, module, ops.clear))
        for k, i in ops.delete:
            c.execute("delete from public.items where user_id = %s and module = %s and kind = %s and id = %s",
                      (user_id, module, k, i))
        versions: dict[Key, int] = {}
        for r in ops.upsert:
            v = c.execute(
                "insert into public.items as i (user_id, module, kind, id, date, payload, updated_at) "
                "values (%s, %s, %s, %s, %s, %s, now()) on conflict (user_id, module, kind, id) do update set "
                "date = excluded.date, payload = excluded.payload, updated_at = now(), version = i.version + 1 "
                "returning version", (user_id, module, r.kind, r.id, r.date, Jsonb(r.payload))).fetchone()[0]
            versions[(r.kind, r.id)] = v
        stored = response(versions)
        if not ops.is_empty:
            c.execute("insert into public.change_log (user_id, module, actor, ops, request_id, before, response) "
                      "values (%s, %s, %s, %s, %s, %s, %s)",
                      (user_id, module, actor, Jsonb(ops.json()), request_id, Jsonb(before),
                       Jsonb(stored) if stored is not None else None))
        return ApplyResult(versions=versions, response=stored)

    @staticmethod
    def _lock(c, user_id: str, module: str, keys: set[Key], clear: list[str]) -> dict[Key, tuple[Any, int]]:
        """The rows about to change (and every row of the cleared kinds), locked until the end of the transaction."""
        out: dict[Key, tuple[Any, int]] = {}
        if keys:
            ks = sorted(keys)
            for k, i, p, v in c.execute(
                    "select kind, id, payload, version from public.items where user_id = %s and module = %s "
                    "and (kind, id) in (select * from unnest(%s::text[], %s::text[])) order by kind, id for update",
                    (user_id, module, [k for k, _ in ks], [i for _, i in ks])).fetchall():
                out[(k, i)] = (p, v)
        if clear:
            for k, i, p, v in c.execute(
                    "select kind, id, payload, version from public.items where user_id = %s and module = %s "
                    "and kind = any(%s) order by kind, id for update", (user_id, module, clear)).fetchall():
                out[(k, i)] = (p, v)
        return out
