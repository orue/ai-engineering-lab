# Metabase

Charts and dashboards over your data. You ask questions with a point-and-click editor or in SQL, save them, and put them on dashboards.

**Not verified on a real server.** This page follows the installer and definitions, not a real run.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 3 (optional) / 1-database |
| You learn | BI, dashboards, SQL |
| RAM | about 1.5 GB |
| Depends on | PostgreSQL |
| Works with | Pipelines (charts over the `lab` database) |
| Cloud equivalent | QuickSight |

One container, `ailab-metabase`.

## Install

PostgreSQL first. Then **Install a stack → Metabase**, or:

```bash
./scripts/install-metabase.sh
```

It creates a `metabase` database and role in PostgreSQL, where Metabase keeps its questions, dashboards and users, generates `METABASE_DB_PASSWORD`, `METABASE_ENCRYPTION_KEY` and `METABASE_SESSION_KEY` in `.env`, and starts the container. The first start sets up the database and can take a few minutes.

## Check it

```bash
./scripts/health.sh
```

`ailab-metabase` should be running. A healthy service has a green dot and a ✓ by `health` and by the port. Then open Metabase.

## Connect

Address: `http://localhost:3002`, or `http://<server>:3002` from another computer.

**There's no login yet.** On the first visit Metabase asks you to make the admin account in the browser. Do it right after installing: until then, anyone who can open the page can make it.

## Add the lab's PostgreSQL

Make a read-only role first, so a chart can't change your data. Open `psql` in the container:

```bash
podman exec -it ailab-postgres psql -U postgres -d lab
```

(`docker exec` under Docker.) Then, with a password of your own:

```sql
CREATE ROLE metabase_reader LOGIN PASSWORD 'choose-a-password';
GRANT CONNECT ON DATABASE lab TO metabase_reader;
GRANT USAGE ON SCHEMA public TO metabase_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO metabase_reader;
ALTER DEFAULT PRIVILEGES FOR ROLE lab IN SCHEMA public GRANT SELECT ON TABLES TO metabase_reader;
```

The last line covers tables the `lab` role makes later. Repeat the grants for other schemas or databases you want to chart. Don't give it the `metabase` database: that's Metabase's own.

In Metabase: **Admin settings → Databases → Add a database → PostgreSQL**:

| Field | Value |
|---|---|
| Host | `ailab-postgres` (PostgreSQL on another server: its address) |
| Port | `5432` |
| Database name | `lab`, or the one you granted |
| Username | `metabase_reader` |
| Password | the one you chose |

The `lab` database comes with [Pipelines](pipelines.md). Without it, use `ai_engineering_lab` (`POSTGRES_DB` in `.env`) and grant on that instead.

## How it fits

- Port 3002 (3000 in the container). Networks `ailab-metabase` and `ailab-net`, so it reaches PostgreSQL by name.
- Volume `ailab-metabase-plugins` for database drivers.
- Image `metabase/metabase:v0.66.1.1`.
- The database settings are written from `.env` into `metabase.env` on each install and update. Edit `.env`, not that file.

## Back up and remove

Everything Metabase saves is in the `metabase` database, which is in the PostgreSQL dump. Untested restore.

`METABASE_ENCRYPTION_KEY` encrypts the data source passwords stored there. It's in `.env`, so keep `BACKUP_STATE` on. Without it, you type those passwords in again.

Delete everything removes the volume, not the `metabase` database. No script drops databases, so drop it by hand if you want it gone.

## When it breaks

| Problem | Fix |
|---|---|
| "Metabase isn't healthy yet" | Probably still setting up. Wait, then `docker logs ailab-metabase` or `journalctl --user -u ailab-metabase.service` |
| "PostgreSQL isn't running" | Install and start it |
| Data source fails with "password authentication failed" | Wrong `metabase_reader` password, or the role is missing |
| A table doesn't show | Missing `GRANT SELECT`, or Metabase hasn't synced. **Admin → Databases → Sync database schema** |

## For production

Plain HTTP, and the setup page is open until the first account is made. About 1.5 GB of RAM (the Java heap is capped at 1 GB). See [Known limits](../guides/production-limits.md).
