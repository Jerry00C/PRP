"""Calls the PRP backend for one tool. Reads go to their route; every change goes to POST /v1/proposals — there is no
other way to write here, and the agent key could not use one anyway (the backend refuses it)."""
from __future__ import annotations

import json
import re
import uuid
from pathlib import Path
from typing import Any

import httpx

TOOLS: list[dict[str, Any]] = json.loads((Path(__file__).parent / "tools.json").read_text())
PENDING = {
    "name": "list_pending_proposals", "proposes": False, "method": "GET", "path": "/v1/proposals",
    "description": "还没被用户确认的提议，按区域合成一次改动。提议之前先看，避免重复；新的提议会叠在它们上面。",
    "inputSchema": {"type": "object", "properties": {}, "required": [], "additionalProperties": False},
}
ALL = {t["name"]: t for t in [PENDING, *TOOLS]}


class ToolError(Exception):
    """Shown to the AI as it is (Chinese, from the backend where possible)."""


class PRP:
    def __init__(self, http: Any, key: str, time_zone: str):
        """`http`: an httpx.Client with the backend's base URL."""
        self.http, self.key, self.time_zone = http, key, time_zone

    def call(self, name: str, args: dict[str, Any]) -> Any:
        t = ALL.get(name)
        if t is None:
            raise ToolError(f"没有这个工具：{name}")
        args = dict(args)
        missing = [k for k in t["inputSchema"]["required"] if k not in args]
        unknown = [k for k in args if k not in t["inputSchema"]["properties"]]
        if missing or unknown:
            raise ToolError("；".join(([f"缺少参数：{', '.join(missing)}"] if missing else [])
                                     + ([f"不认识的参数：{', '.join(unknown)}"] if unknown else [])))

        def fill(m: re.Match[str]) -> str:
            v = str(args.pop(m[1]))
            if not v or v == ".." or re.search(r"[/?#%\s]", v):
                raise ToolError(f"{m[1]} 不对：{v}")
            return v
        path = re.sub(r"\{(\w+)\}", fill, t["path"])
        body = args.pop("body", None)
        if t["proposes"]:
            note = args.pop("reason")
            r = self._send("POST", "/v1/proposals", json={"method": t["method"], "path": path, "body": body, "note": note},
                           headers={"Idempotency-Key": str(uuid.uuid4())})
            return {"status": "已提交，等用户在 App「待确认」里确认；现在数据还没有变", "area": t["area"],
                    "result": r.get("result"), "changes": r.get("changes")}
        return self._send(t["method"], path, json=body, params={k: v for k, v in args.items() if v is not None})

    def _send(self, method: str, path: str, *, headers: dict[str, str] | None = None, **kw: Any) -> Any:
        h = {"Authorization": f"Bearer {self.key}", "X-Time-Zone": self.time_zone, **(headers or {})}
        for attempt in (1, 2):                                      # the Idempotency-Key makes the second try safe
            try:
                r = self.http.request(method, path, headers=h, **kw)
                break
            except httpx.TransportError:
                if attempt == 2:
                    raise ToolError("连不上 PRP 后端，请稍后再试") from None
        try:
            data = r.json()
        except ValueError:
            data = {}
        if r.status_code == 401:
            raise ToolError("密钥无效或已撤销：请用户在 App「账号 → AI 连接」新建一个，再运行 prp-mcp set-key")
        if r.status_code >= 400:
            d = data if isinstance(data, dict) else {}
            detail = "；".join(f"{'.'.join(str(x) for x in e.get('loc', []))}: {e.get('msg')}" for e in d.get("details") or [])
            raise ToolError((d.get("message") or f"后端出错（HTTP {r.status_code}）") + (f"（{detail}）" if detail else ""))
        return data
