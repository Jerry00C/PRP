# PRP MCP

让 Claude 这类 AI 读你的训练、饮食和一念，并**提议**改动。提议在 App「待确认」里由你确认后才写入。

需要后端已部署、`20261225000000_agent_proposals.sql` 已在 Supabase 执行。

1. App：Mine → 账号 → AI 连接 → 新建密钥，复制。
2. Mac：在项目根目录运行 `uv tool install ./mcp`，装到 `~/.local/bin/prp-mcp`。
   不要让 AI 客户端直接从「文稿」里用 `uv run` 启动：客户端给的当前文件夹可能打不开，`uv` 会报 `Current directory does not exist` 并退出。
   改了 `mcp/` 的代码后要重装：`uv tool install --reinstall ./mcp`。
3. 存密钥：`~/.local/bin/prp-mcp set-key`，粘贴（不会显示）。存在 `~/.config/prp/agent-key`，只有你能读。
4. 接到 AI 客户端（把 `<你>` 换成 Mac 用户名）：
   - ChatGPT 桌面版 / VSCode 插件：在 `~/.codex/config.toml` 加下面一段，然后重启客户端。
     ```toml
     [mcp_servers.prp]
     command = "/Users/<你>/.local/bin/prp-mcp"
     cwd = "/Users/<你>"
     startup_timeout_sec = 30
     ```
   - Claude Code：`claude mcp add prp -- ~/.local/bin/prp-mcp`

环境变量（可选）：`PRP_API_URL`、`PRP_TIME_ZONE`、`PRP_AGENT_KEY`。

工具清单 `src/prp_mcp/tools.json` 由后端接口生成：`cd backend && uv run python ../mcp/scripts/gen_tools.py`。
测试：`cd mcp && uv run pytest -q`；`cd backend && uv run pytest -q tests/test_mcp.py`。
