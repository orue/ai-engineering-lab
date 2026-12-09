#!/usr/bin/env python3
"""A small MCP server for the lab: read-only queries on the "lab" PostgreSQL
database and the lab's stack catalog. See README.md for how to connect a client.

Settings (environment):
  LAB_PG_HOST, LAB_PG_PORT, LAB_PG_DATABASE, LAB_PG_USER, LAB_PG_PASSWORD
  LAB_REPO   path of this repository, for the catalog (default: two folders up)
"""

from __future__ import annotations

import json
import os
import subprocess
import sys

from mcp.server.fastmcp import FastMCP

import guard

mcp = FastMCP("ai-lab")
REPO = os.environ.get("LAB_REPO") or os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))


def _connect():
    import psycopg

    e = os.environ
    return psycopg.connect(
        host=e.get("LAB_PG_HOST", "localhost"),
        port=e.get("LAB_PG_PORT", "5432"),
        dbname=e.get("LAB_PG_DATABASE", "lab"),
        user=e.get("LAB_PG_USER", "lab"),
        password=e["LAB_PG_PASSWORD"],
        options="-c default_transaction_read_only=on -c statement_timeout=10000",
        autocommit=True,
    )


@mcp.tool()
def query_lab(sql: str, limit: int = 100) -> str:
    """Run one read-only SELECT on the lab database and return the rows as JSON."""
    statement = guard.check_select(sql)
    rows_wanted = guard.clamp_limit(limit)
    with _connect() as conn:
        cur = conn.execute(f"SELECT * FROM ({statement}) AS q LIMIT {rows_wanted}")
        names = [d.name for d in cur.description]
        return json.dumps([dict(zip(names, row)) for row in cur.fetchall()], default=str)


@mcp.tool()
def list_tables() -> str:
    """List the tables and views in the lab database, with their schemas."""
    return query_lab(
        "SELECT table_schema, table_name, table_type FROM information_schema.tables "
        "WHERE table_schema NOT IN ('pg_catalog', 'information_schema') ORDER BY 1, 2",
        limit=guard.MAX_ROWS,
    )


@mcp.tool()
def lab_catalog() -> str:
    """The lab's stacks: what each is, its tier, learning phase, ports and status."""
    out = subprocess.run(["bash", os.path.join(REPO, "scripts", "catalog.sh")], capture_output=True, text=True, check=True)
    return json.dumps(guard.summarize_catalog(out.stdout))


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--check":
        print("ok")
    else:
        mcp.run()
