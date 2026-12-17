# PostgreSQL + pgAdmin

PostgreSQL 17 with pgvector and `pg_stat_statements` already set up, plus pgAdmin, a web page for managing the database, browsing tables and running SQL. Most other stacks keep their data here, each in its own database.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 1 (minimum) / 1-database |
| You learn | SQL, data modeling, vector search, query tuning |
| RAM | about 3 GB |
| Depends on | nothing |
| Cloud equivalent | RDS / Aurora |
| Verified | PostgreSQL on Docker. pgAdmin not yet; Podman and rootless Docker no |

Commands below use `docker`. On Podman, use `podman`. Rootful Docker may need `sudo`.

## Install

Menu: **Install a stack → PostgreSQL**, or:

```bash
./scripts/install-postgres.sh
```

It generates `POSTGRES_PASSWORD` and `PGADMIN_DEFAULT_PASSWORD` in `.env` if they are missing or still `changeme_`.

## Check it

```bash
docker exec ailab-postgres pg_isready
```

You should see `accepting connections`.

```bash
docker exec ailab-postgres psql -U postgres -c '\dx'
```

The list should include `vector` and `pg_stat_statements`. If you changed `POSTGRES_USER`, use that name.

## Connect

| | Address | Login |
|---|---|---|
| pgAdmin | `http://<server>:5050` | `PGADMIN_DEFAULT_EMAIL`, `PGADMIN_DEFAULT_PASSWORD` |
| PostgreSQL | `<server>:5432` | `POSTGRES_USER`, `POSTGRES_PASSWORD`, database `POSTGRES_DB` |

The values are in `.env` (menu: **Edit settings (.env)**). pgAdmin already lists a server called "AI Engineering Lab (PostgreSQL)". It asks for `POSTGRES_PASSWORD` when you connect. The login and the server list are set on pgAdmin's first start; later changes to `.env` don't change them.

If you're moving from CloudBeaver, run the installer again. It removes CloudBeaver and keeps its volume, `ailab-cloudbeaver-data`; delete that with `docker volume rm` when you don't need it. A firewall rule you opened for port 8978 also stays until you delete it.

From your own computer:

```bash
psql -h <server> -p 5432 -U postgres -d ai_engineering_lab
```

If nothing answers, see [Accessing the lab](../guides/accessing-the-lab.md).

## How it fits

- Containers: `ailab-postgres`, `ailab-pgadmin`. Ports 5432 and 5050.
- Networks: a private `ailab-postgres`, and the shared `ailab-net`. Other containers reach the database at `ailab-postgres:5432`.
- Volumes: `ailab-postgres-data`, `ailab-pgadmin-data`.
- Images: `pgvector/pgvector:0.8.7-pg17-trixie`, `dpage/pgadmin4:9.20`.
- Other stacks create their own database here: `litellm`, `langfuse`, `airflow`, `lab`, `metabase`, `n8n`, `mlflow` and `forgejo`. Streaming adds a `debezium` role with replication rights.
- To use a database on another server, set `POSTGRES_HOST` in `.env` ([Multi-server](../MULTI-SERVER.md)).

PostgreSQL runs with default settings plus `pg_stat_statements` and `wal_level=logical`, which [Streaming](streaming.md)'s Debezium needs to read changes. Changing `wal_level` takes a restart; **Update All** does it once. With Streaming installed, a replication slot may hold back at most 10 GB of WAL (`max_slot_wal_keep_size`, set by its installer). Nothing else is tuned.

## Back up and remove

**Back up now** saves both volumes and a SQL dump ([Backup](../BACKUP.md)). Restore has not been tried on a real server.

**Remove a stack → Keep data** leaves the volumes, so a reinstall finds your data. **Delete everything** removes them for good.

`upgrade.sh` never changes the PostgreSQL version. A new major version can't start on an old data volume, so a major upgrade means a dump and restore by hand.

## When it breaks

| Problem | Fix |
|---|---|
| Installer can't create extensions | PostgreSQL wasn't healthy yet. Wait, then run the installer again |
| You changed `POSTGRES_PASSWORD` and logins still use the old one | PostgreSQL sets the password when the volume is first created. Use `ALTER ROLE`, then update `.env` |
| `network ailab-net declared as external` (fresh Docker server) | Fixed in 9ef6649. `git pull` and install again |

More in [Troubleshooting](../guides/troubleshooting.md).

## For production

Port 5432 is plain, unencrypted PostgreSQL. There is no replication (a second live copy), connection pooling or point-in-time recovery (going back to a chosen moment). See [Known limits](../guides/production-limits.md).
