# Langfuse

**For:** learners (see what happens inside an LLM call), engineers (traces, cost and evaluations for every call through the gateway), production readers (see [Production notes](#production-notes)).

> **Not verified on a real server** on any runtime. This page follows the installer and the definitions, not a real run. Expect rough edges and please report them. See [status](../guides/status.md).

| | |
|---|---|
| Tier | 2: recommended |
| Learning phase | 5-ai |
| RAM (estimate) | about 6 GB (limits: web 1.5 GB, worker 1 GB, ClickHouse 2 GB, Valkey 256 MB) |
| Depends on | PostgreSQL, Object storage |
| Works best with | LLM gateway (traces its calls) |
| Skills | LLM observability, tracing, evaluation |
| Cloud equivalent | LangSmith |
| Verified on a real server | No |

## What it is

**LLM observability** means recording each model call: the prompt, the answer, how long it took and what it cost. Langfuse stores these as **traces** and lets you score them in **evaluations**.

Four containers make it up:
- `ailab-langfuse-web`: the web page and API.
- `ailab-langfuse-worker`: background processing.
- `ailab-clickhouse`: the analytics database for traces.
- `ailab-valkey`: a queue and cache (an open-source Redis alternative).

ClickHouse and Valkey are on a private network and not published.

## Install

You need PostgreSQL and Object storage first. The menu adds them for you.

Menu: **Install a stack → Langfuse**. Or:

```bash
./scripts/install-langfuse.sh
```

The installer:
- generates its secrets, the `ai-lab` project's keys and an admin password in `.env`;
- creates a `langfuse` role and database in PostgreSQL;
- uses the `langfuse` bucket of object storage;
- if the LLM gateway is installed, redeploys it with Langfuse's callback turned on.

**The first start runs database migrations and can take several minutes.** The installer waits up to five minutes and then warns instead of failing.

## Check it works

Commands use `docker`; on Podman use `podman`.

```bash
./scripts/health.sh
```

Expect `ailab-langfuse-web`, `ailab-langfuse-worker`, `ailab-clickhouse` and `ailab-valkey` running.

Then the real test:
1. Make a call through LiteLLM (see the [LLM gateway](llm.md) chat request).
2. Open Langfuse, choose the `ai-lab` project, and open **Tracing**.
3. Expect the call to appear as a trace within a short time.

If it doesn't, see [Common failures](#common-failures).

## Reach it

| What | Address | Credentials |
|---|---|---|
| Langfuse | the `LANGFUSE_URL` in `.env` (default `http://localhost:3001`) | user `admin@ailab.local`, password `LANGFUSE_ADMIN_PASSWORD` in `.env` |
| API keys (for code) | project `ai-lab` | `LANGFUSE_PUBLIC_KEY` and `LANGFUSE_SECRET_KEY` in `.env` |

**From another computer, set `LANGFUSE_URL` first.** It defaults to `localhost`, and the login redirects use it. Put the server's address there with the menu's **Edit settings (.env)**, then run `./scripts/install-langfuse.sh` again. File uploads in the UI also go through your browser, so they need an address your browser can reach.

## How it connects

| | |
|---|---|
| Containers | `ailab-langfuse-web`, `ailab-langfuse-worker`, `ailab-clickhouse`, `ailab-valkey` |
| Port | 3001 (web, inside 3000) |
| Networks | `ailab-langfuse` (private, all four); web and worker also join `ailab-net` |
| Volumes | `ailab-clickhouse-data`, `ailab-valkey-data` |
| `.env` keys | `LANGFUSE_URL`, `LANGFUSE_HOST` (internal address, written by the installer), `LANGFUSE_PUBLIC_KEY`, `LANGFUSE_SECRET_KEY`, `LANGFUSE_ADMIN_PASSWORD`, `LANGFUSE_DB_PASSWORD`, `LANGFUSE_CLICKHOUSE_PASSWORD`, `LANGFUSE_NEXTAUTH_SECRET`, `LANGFUSE_SALT`, `LANGFUSE_ENCRYPTION_KEY`, `S3_*` |
| Images | Langfuse 4.95.0, ClickHouse 26.3.62.3, Valkey 8.1.4 |
| Databases | `langfuse` in [PostgreSQL](postgres.md); the `langfuse` bucket in [Object storage](object-storage.md) |

Its container settings are written from `.env` into a `langfuse.env` file on each install and update. Change `.env`, not that file.

Who sends it data:
- [LLM gateway](llm.md): LiteLLM's callback, once Langfuse is installed.
- The [starter pipeline](../../examples/starter-pipeline/README.md): the notebook and `run_eval.py` record traces and scores.
- Your own code: use the `ai-lab` keys and `LANGFUSE_HOST`.

## Swap or extend

- **Another project or user:** create them in the web page.
- **Another S3 provider:** Langfuse reads the `S3_*` settings. `STACK_S3_TESTED` records only Garage as tested for it.
- **More retention or storage:** nothing is configured. ClickHouse keeps data until its volume fills.

## Backup and removal

- **Back up:** the PostgreSQL dump includes the `langfuse` database. The ClickHouse volume holds the traces themselves. Use the menu's **Back up now**. *Unverified.*
- **Remove, keep data:** volumes stay.
- **Remove, delete everything:** deletes the ClickHouse and Valkey volumes, so the traces go. The `langfuse` database and role inside PostgreSQL are not dropped (no script drops databases), so settings, users and prompts stay there until you delete them by hand.

## Common failures

| Symptom | Cause | Fix |
|---|---|---|
| "Langfuse isn't healthy yet" after install | The first start is still migrating | Wait a few minutes, then `docker logs ailab-langfuse-web` (Podman: `journalctl --user -xeu ailab-langfuse-web`) |
| Login works on the server but not from your computer | `LANGFUSE_URL` is still `localhost` | Set it to the server's address and run the installer again |
| No traces from LiteLLM | LiteLLM was not redeployed after Langfuse | Run `./scripts/install-llm.sh` (or the Langfuse installer) |
| Installer says object storage isn't set up | No S3 keys in `.env` | Install Object storage first |
| Uploads in the UI fail | Browser cannot reach the storage address | Check the `S3_ENDPOINT` your browser sees |

## Production notes

- Uses four containers and about 6 GB of RAM. Do not put it on a server that is already near its limit.
- Plain HTTP, one admin account created from `.env`.
- Traces contain your prompts and answers. Treat that data as sensitive.
- The first admin password lives in `.env`.
- See [Known limits for production](../guides/production-limits.md).
