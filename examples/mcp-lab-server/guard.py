"""The rules the MCP server applies before it touches PostgreSQL. Standard
library only, so they are easy to test (test_guard.py) and to read.

The server connects with a read-only session as well; this is the first line of
defense, not the only one.
"""

from __future__ import annotations

import json
import re

MAX_ROWS = 500
_FORBIDDEN = re.compile(
    r"\b(insert|update|delete|drop|alter|create|grant|revoke|truncate|copy|call|do|merge|vacuum|"
    r"reindex|cluster|refresh|lock|listen|notify|set|reset|execute|prepare|pg_sleep|pg_read_file|"
    r"pg_read_binary_file|lo_import|lo_export|dblink)\b",
    re.IGNORECASE,
)


class QueryRefused(ValueError):
    pass


def _strip_comments_and_strings(sql: str) -> str:
    sql = re.sub(r"--[^\n]*", " ", sql)
    sql = re.sub(r"/\*.*?\*/", " ", sql, flags=re.DOTALL)
    return re.sub(r"'(?:[^']|'')*'", "''", sql)


def check_select(sql: str) -> str:
    """Return the statement without a trailing semicolon, or raise QueryRefused."""
    if not isinstance(sql, str) or not sql.strip():
        raise QueryRefused("Give a SELECT statement.")
    bare = _strip_comments_and_strings(sql).strip().rstrip(";").strip()
    if ";" in bare:
        raise QueryRefused("One statement at a time.")
    if not re.match(r"^(select|with|values|table|explain\s+select)\b", bare, re.IGNORECASE):
        raise QueryRefused("Only SELECT (or WITH ... SELECT) statements are allowed.")
    found = _FORBIDDEN.search(bare)
    if found:
        raise QueryRefused(f"'{found.group(0)}' isn't allowed in a read-only query.")
    return sql.strip().rstrip(";").strip()


def clamp_limit(limit: int | None) -> int:
    try:
        value = int(limit) if limit is not None else 100
    except (TypeError, ValueError):
        raise QueryRefused("limit must be a number.") from None
    return max(1, min(value, MAX_ROWS))


def summarize_catalog(catalog_json: str, installed_only: list[str] | None = None) -> list[dict]:
    """The lab catalog (scripts/catalog.sh output) as a short list per stack."""
    data = json.loads(catalog_json)
    stacks = data["stacks"] if isinstance(data, dict) else data
    out = []
    for s in stacks:
        if installed_only is not None and s["key"] not in installed_only:
            continue
        out.append({
            "key": s["key"],
            "name": s.get("name"),
            "status": s.get("status"),
            "tier": s.get("tier"),
            "phase": s.get("phase"),
            "summary": s.get("summary"),
            "ports": [x["port"] for x in s.get("services", []) if x.get("port")],
        })
    return out
