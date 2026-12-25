"""The MCP server as a client sees it, over stdio, against a small fake backend that records what it was asked."""
import json
import os
import sys
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

import anyio
import pytest
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

from prp_mcp.client import ALL


@pytest.fixture()
def backend():
    seen = []

    class H(BaseHTTPRequestHandler):
        def _do(self):
            n = int(self.headers.get("content-length") or 0)
            seen.append((self.command, self.path, json.loads(self.rfile.read(n)) if n else None, dict(self.headers)))
            bad = "nope" in self.path
            out = json.dumps({"error": "refused", "message": "找不到"} if bad else {"result": {"ok": 1}, "changes": {}}).encode()
            self.send_response(422 if bad else 200)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(out)))
            self.end_headers()
            self.wfile.write(out)
        do_GET = do_POST = do_PUT = do_DELETE = _do

        def log_message(self, *a):
            pass
    s = HTTPServer(("127.0.0.1", 0), H)
    threading.Thread(target=s.serve_forever, daemon=True).start()
    yield f"http://127.0.0.1:{s.server_port}", seen
    s.shutdown()


def test_over_stdio(backend):
    url, seen = backend

    async def go():
        p = StdioServerParameters(command=sys.executable, args=["-c", "from prp_mcp.server import main; main()"],
                                  env={**os.environ, "PRP_API_URL": url, "PRP_AGENT_KEY": "prp_agent_test", "PRP_TIME_ZONE": "Asia/Tokyo"})
        async with stdio_client(p) as (r, w), ClientSession(r, w) as s:
            await s.initialize()
            tools = (await s.list_tools()).tools
            assert {t.name for t in tools} == set(ALL)
            a = await s.call_tool("propose_skip_meal", {"meal_id": "2026-11-26:lunch", "body": {"skipped": True}, "reason": "断食"})
            b = await s.call_tool("get_day_diet", {"date": "2026-11-26"})
            c = await s.call_tool("get_day_diet", {"date": "nope"})
            d = await s.call_tool("get_day_diet", {"date": "x/../../clear"})
            e = await s.call_tool("propose_skip_meal", {"meal_id": "2026-11-26:lunch"})
            return a, b, c, d, e
    a, b, c, d, e = anyio.run(go)
    assert not a.is_error and "还没有变" in a.content[0].text and not b.is_error
    assert c.is_error and c.content[0].text == "找不到"
    assert d.is_error and "date 不对" in d.content[0].text and e.is_error and "缺少参数：body, reason" in e.content[0].text
    assert [(m, p) for m, p, _, _ in seen] == [("POST", "/v1/proposals"), ("GET", "/v1/health/days/2026-11-26/diet"), ("GET", "/v1/health/days/nope/diet")]
    assert seen[0][2] == {"method": "POST", "path": "/v1/health/meals/2026-11-26:lunch/skip", "body": {"skipped": True}, "note": "断食"}
    assert seen[0][3]["Authorization"] == "Bearer prp_agent_test"


def test_every_change_is_a_proposal():
    for t in ALL.values():
        assert t["proposes"] == t["name"].startswith("propose_")
        assert t["proposes"] or t["method"] == "GET" or t["path"] == "/v1/health/macro", t["name"]
