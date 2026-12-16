# Langfuse

Records every LLM call: prompt, answer, time and cost. These records are called traces, and Langfuse lets you score them too.

**Not verified on a real server.** This page follows the installer and definitions, not a real run.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 2 (recommended) / 5-ai |
| You learn | Tracing and evaluating LLM apps |
| RAM | about 6 GB |
| Depends on | PostgreSQL, Object storage |
| Works with | LLM gateway (traces its calls) |
| Cloud equivalent | LangSmith |

It runs four containers: `ailab-langfuse-web`, `ailab-langfuse-worker`, `ailab-clickhouse` (trace storage) and `ailab-valkey` (queue and cache). ClickHouse and Valkey stay on a private network.

## Install

PostgreSQL and Object storage first. Then **Install a stack → Langfuse**, or:

```bash
./scripts/install-langfuse.sh
```

It generates its secrets and keys in `.env`, creates a `langfuse` database in PostgreSQL, uses the `langfuse` bucket, creates a project called `ai-lab`, and redeploys the LLM gateway with Langfuse's callback on.

The first start runs database migrations and can take several minutes. The installer waits five minutes, then warns instead of failing.

## Check it

```bash
./scripts/health.sh
```

All four services should be running. A healthy service has a green dot and a ✓ by `health`; one with a published port also has a ✓ by the port. `-` means there's nothing to check. Then make a call through the gateway (see the [LLM guide](llm.md#check-it)), open Langfuse, choose the `ai-lab` project and look under **Tracing**. The call should show up as a trace.

## Connect

Address: `LANGFUSE_URL` in `.env`, default `http://localhost:3001`. Login: `admin@ailab.local` and `LANGFUSE_ADMIN_PASSWORD`. Keys for your own code: `LANGFUSE_PUBLIC_KEY` and `LANGFUSE_SECRET_KEY`.

**From another computer, change `LANGFUSE_URL` to the server's address and run the installer again.** Logins redirect to that URL, and file uploads in the UI go through your browser.

## How it fits

- Port 3001 (web). Web and worker join `ailab-net`.
- Volumes `ailab-clickhouse-data`, `ailab-valkey-data`.
- Images: Langfuse 4.95.0, ClickHouse 26.3.62.3, Valkey 8.1.4.
- Settings are written from `.env` into `langfuse.env` on each install and update. Edit `.env`, not that file.
- The [starter pipeline](../../examples/starter-pipeline/README.md) sends traces and scores here too.

## Back up and remove

The traces are in the ClickHouse volume. The `langfuse` database in PostgreSQL is in the PostgreSQL dump. Both untested for restore.

Delete everything removes the volumes, but not the `langfuse` database in PostgreSQL. No script drops databases, so drop it by hand if you want it gone.

## When it breaks

| Problem | Fix |
|---|---|
| "Langfuse isn't healthy yet" | Probably still migrating. Wait, then check `docker logs ailab-langfuse-web` |
| Login fails from your computer | `LANGFUSE_URL` is still `localhost` |
| No traces from LiteLLM | Run `./scripts/install-llm.sh` again |
| "Object storage isn't set up" | Install it first |

## For production

About 6 GB of RAM. Traces hold your prompts and answers, so treat them as sensitive. One admin account, plain HTTP. See [Known limits](../guides/production-limits.md).
