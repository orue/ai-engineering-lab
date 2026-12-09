# MCP lab server

A small [MCP](https://modelcontextprotocol.io) server for the lab, so an AI client can look at your data and your stacks:

| Tool | What it does |
|---|---|
| `query_lab(sql, limit)` | One read-only `SELECT` on the `lab` database (the one the starter pipeline fills). At most 500 rows. |
| `list_tables()` | The tables and views in that database |
| `lab_catalog()` | The lab's stacks: tier, phase, ports, status (from `scripts/catalog.sh`) |

Queries are checked first (`guard.py`: one statement, `SELECT`/`WITH` only, no writes, DDL or `pg_sleep`) and then run in a read-only session with a 10 second timeout, as the `lab` role.

## Run it

You need Python 3.10+ and the packages in `requirements.txt`. Easiest is JupyterLab's container, which has `mcp` and `psycopg` and the lab's settings; or anywhere that can reach PostgreSQL:

```bash
python3 -m venv .venv && . .venv/bin/activate
pip install -r examples/mcp-lab-server/requirements.txt
export LAB_PG_HOST=<server> LAB_PG_PASSWORD=<LAB_DB_PASSWORD from .env>   # port 5432, database lab, user lab by default
python3 examples/mcp-lab-server/server.py --check     # prints ok
```

## Connect a client

The server speaks MCP over stdio. For Claude Code:

```bash
claude mcp add ai-lab --env LAB_PG_HOST=<server> --env LAB_PG_PASSWORD=<password> -- \
    python3 /path/to/ai-engineering-lab/examples/mcp-lab-server/server.py
```

For a client with a JSON config:

```json
{
  "mcpServers": {
    "ai-lab": {
      "command": "python3",
      "args": ["/path/to/ai-engineering-lab/examples/mcp-lab-server/server.py"],
      "env": { "LAB_PG_HOST": "<server>", "LAB_PG_PASSWORD": "<password>" }
    }
  }
}
```

PostgreSQL has to be reachable from where the client runs (see `docs/LAN-ACCESS.md`). Don't expose it to the internet.

## Test

```bash
python3 -m unittest discover -s examples/mcp-lab-server -v
```

The tests cover the query rules and the catalog summary and need no database.
