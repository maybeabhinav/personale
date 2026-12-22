# personale-mcp

MCP server and Claude Code plugin for Personale, a local activity tracker whose Spring Boot REST API runs on `http://localhost:8696`.

The server uses the official Python `mcp` SDK with FastMCP over stdio and calls Personale with `httpx`. It exposes tools for current activity, daily summaries, range summaries, insights, interruptors, and browser domain breakdowns. It can also manage client rules, report time per client, and turn title recording on or off.

## Environment

| Variable | Default | Description |
| --- | --- | --- |
| `PERSONALE_BASE_URL` | `http://localhost:8696` | Base URL for the local Personale backend. |
| `PERSONALE_DAY_START_HOUR` | `4` | Hour used by Personale to anchor the activity day. |
| `PERSONALE_TARGET_HOURS` | `12` | Daily target hours used by the current activity tool. |

## Install in Claude Code

```
/plugin install personale --marketplace maybeabhinav/personale
```

The plugin adds the tools and a skill that sets up client rules with you. It needs [uv](https://docs.astral.sh/uv/).

For another MCP client, run this command over stdio:

```sh
uvx --from /path/to/personale/tools/personale-mcp personale-mcp
```

## Development

```sh
uv venv .venv
uv pip install -e ".[dev]" -q
.venv/bin/pytest -q
```
