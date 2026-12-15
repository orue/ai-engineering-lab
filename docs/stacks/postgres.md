# PostgreSQL + CloudBeaver

**For:** learners (SQL and data modeling), engineers (a database with vector search ready to use), production readers (see [Production notes](#production-notes)).

| | |
|---|---|
| Tier | 1: minimum |
| Learning phase | 1-sql |
| RAM (estimate) | about 3 GB (memory limits: 2 GB database, 1 GB CloudBeaver) |
| Depends on | nothing |
| Needed by | LLM gateway, JupyterLab, Langfuse, Pipelines |
| Skills | SQL, data modeling, vector search, query tuning |
| Cloud equivalent | RDS / Aurora |
| Verified on a real server | Docker: yes. Podman: no. Rootless Docker: no |

## What it is

- **PostgreSQL 17** with two extensions already created: `pgvector` (store and search embeddings) and `pg_stat_statements` (which queries are slow).
- **CloudBeaver**, a web page to browse tables and run SQL. Nothing to install on your computer.

Most other stacks keep their data here, each in its own database.

## Install

Menu: **Install a stack → PostgreSQL**. Or:

```bash
./scripts/install-postgres.sh
```

The installer generates `POSTGRES_PASSWORD` and `CB_ADMIN_PASSWORD` in `.env` if they are missing or still `changeme_…`, starts both containers, and creates the extensions in `template1`, `postgres` and your database.

## Check it works

Commands below use `docker`. On Podman use `podman`. Rootful Docker may need `sudo` in front.

```bash
docker exec ailab-postgres pg_isready
```

Expect `accepting connections`.

```bash
docker exec ailab-postgres psql -U postgres -c '\dx'
```

Expect `vector` and `pg_stat_statements` in the list. If you changed `POSTGRES_USER` in `.env`, use that name instead of `postgres`.

```bash
./scripts/health.sh
```

Expect `ailab-postgres` and `ailab-cloudbeaver` running.

## Reach it

| What | Address | Credentials |
|---|---|---|
| CloudBeaver | `http://<server>:8978` | `CB_ADMIN_NAME` and `CB_ADMIN_PASSWORD` in `.env` |
| PostgreSQL | `<server>:5432` | `POSTGRES_USER` and `POSTGRES_PASSWORD`; database `POSTGRES_DB` |

Open `.env` with the menu's **Edit settings (.env)**. Do not paste its values into chats or tickets.

CloudBeaver already has a connection called **AI Engineering Lab (PostgreSQL)**. It does not store the database password, so it asks once: use `POSTGRES_PASSWORD`.

From another computer with `psql`:

```bash
psql -h <server> -p 5432 -U postgres -d ai_engineering_lab
```

Use your own `POSTGRES_DB` name if it differs. If the page or port does not answer, see [Accessing the lab](../guides/accessing-the-lab.md).

## How it connects

| | |
|---|---|
| Containers | `ailab-postgres`, `ailab-cloudbeaver` |
| Ports | 5432 (database), 8978 (CloudBeaver) |
| Networks | `ailab-postgres` (private to this stack) and the shared `ailab-net` |
| Volumes | `ailab-postgres-data`, `ailab-cloudbeaver-data` |
| `.env` keys | `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`, `CB_ADMIN_NAME`, `CB_ADMIN_PASSWORD` |
| Image | `pgvector/pgvector:0.8.7-pg17-trixie`, `dbeaver/cloudbeaver:26.3.0` |

Other containers on `ailab-net` reach the database at `ailab-postgres:5432`. That is how they connect without using the published port.

Other stacks create their own database and login here when you install them:

| Stack | Database and role |
|---|---|
| LLM gateway | `litellm` |
| Langfuse | `langfuse` |
| Pipelines | `airflow` and `lab` (pgvector) |

Only the LLM gateway is verified. The others are marked so in [status](../guides/status.md).

## Swap or extend

- **Add a database** in CloudBeaver or with `psql`. Create one role per app instead of sharing the admin login.
- **Add more connections** in CloudBeaver. They are stored in the `ailab-cloudbeaver-data` volume.
- **PostgreSQL runs with the default settings**, plus `pg_stat_statements`. The lab does not tune memory or connections.
- **Another server's database:** set `POSTGRES_HOST` in `.env`. See [Multi-server](../MULTI-SERVER.md).

## Backup and removal

- **Back up:** menu **Back up now**. It saves both volumes and a SQL dump (`postgresql.sql.gz`). Details: [Backup](../BACKUP.md). *Backup and restore have not been run on a real server.*
- **Remove, keep data:** menu **Remove a stack → Keep data**. Reinstalling picks the data up again.
- **Remove, delete everything:** menu **Remove a stack → Delete everything**. This deletes the volumes and cannot be undone.
- **Version updates:** `upgrade.sh` never changes the PostgreSQL version. A new major version cannot start on an old data volume, so a major upgrade is a dump and restore you do yourself.

## Common failures

| Symptom | Cause | Fix |
|---|---|---|
| Installer says it could not create extensions | PostgreSQL was not healthy yet | Wait a minute, run `./scripts/install-postgres.sh` again |
| You changed `POSTGRES_PASSWORD` in `.env` and logins still use the old one | PostgreSQL sets the password when the data volume is first created. Editing `.env` later does not change it | Change it inside the database (`ALTER ROLE …`), then update `.env` |
| CloudBeaver asks for a password | By design: it does not save it | Enter `POSTGRES_PASSWORD` |
| Another stack cannot connect | PostgreSQL is not running, or it is on another server | `./scripts/health.sh`; with several servers see [Multi-server](../MULTI-SERVER.md) |
| `network ailab-net declared as external, but could not be found` (Docker, first install on a fresh server) | A bug fixed in commit 9ef6649 | `git pull`, then run the installer again. See [Troubleshooting](../guides/troubleshooting.md) |

## Production notes

- Port 5432 is published with no TLS. Keep it on a private network and see [Accessing the lab](../guides/accessing-the-lab.md#publish-address).
- Rootful Docker's published ports bypass UFW.
- No replication, no high availability, no connection pooling and no tuning.
- Backups are volume copies plus a dump, with no point-in-time recovery. Restore is unverified.
- All of the above, and more, in [Known limits for production](../guides/production-limits.md).
