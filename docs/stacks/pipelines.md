# Pipelines (Airflow + dbt)

**For:** learners (orchestration and the modern data stack), engineers (scheduled ELT with dbt and dlt into PostgreSQL), production readers (see [Production notes](#production-notes)).

> **Not verified on a real server** on any runtime. This page follows the installer and the definitions, not a real run. See [status](../guides/status.md).

| | |
|---|---|
| Tier | 2: recommended |
| Learning phase | 2-pipelines |
| RAM (estimate) | about 4 GB (limits: API 1 GB, scheduler 1 GB, DAG processor 768 MB, triggerer 512 MB) |
| Depends on | PostgreSQL |
| Works best with | JupyterLab, LLM gateway, Langfuse (for the starter pipeline) |
| Skills | orchestration, dbt, data pipelines |
| Cloud equivalent | MWAA / Cloud Composer |
| Verified on a real server | No |

## What it is

**Airflow** runs your data jobs on a schedule or on demand. A job is a **DAG**: a Python file that lists tasks and which must finish before which. This stack runs Airflow 3 with the LocalExecutor (tasks run inside the scheduler's container, no separate workers) as four containers: API server (the web page), scheduler, DAG processor and triggerer.

The image is built on your server and adds:
- **dbt Core** with the PostgreSQL adapter (SQL transformations),
- **dlt** (loading data from sources),
- **Cosmos** (runs dbt projects as Airflow tasks).

## Install

Install PostgreSQL first. The menu adds it for you.

Menu: **Install a stack → Pipelines**. Or:

```bash
./scripts/install-pipelines.sh
```

The installer:
- builds the image (a download of some size, only the first time);
- creates two databases and roles in PostgreSQL: `airflow` (Airflow's own data) and `lab` (where your pipelines write, with pgvector);
- generates the Fernet key, JWT secret and admin password in `.env`;
- starts the four containers. **The first start migrates the database and can take a few minutes.**

## Check it works

```bash
./scripts/health.sh
```

Expect all four `ailab-airflow-*` services running. Then open Airflow and sign in as `admin`.

The checklist for this stack is: all four containers stay up, and you can sign in as `admin`.

## Reach it

| What | Address | Credentials |
|---|---|---|
| Airflow | the `PIPELINES_URL` in `.env` (default `http://localhost:8085`) | user `admin`, password `AIRFLOW_ADMIN_PASSWORD` in `.env` |
| `lab` database | PostgreSQL on port 5432 | role `lab`, password `LAB_DB_PASSWORD` in `.env` |

**From another computer, set `PIPELINES_URL`** to the server's address in `.env`, then run the installer again.

## How it connects

| | |
|---|---|
| Containers | `ailab-airflow-api`, `ailab-airflow-scheduler`, `ailab-airflow-dag-processor`, `ailab-airflow-triggerer` |
| Port | 8085 (API, inside 8080) |
| Networks | `ailab-pipelines` (private) and `ailab-net` |
| Volumes | `ailab-airflow-dags` (your DAG files), `ailab-airflow-logs` |
| `.env` keys | `PIPELINES_URL`, `PIPELINES_DB_PASSWORD`, `LAB_DB_PASSWORD`, `AIRFLOW_JWT_SECRET`, `AIRFLOW_FERNET_KEY`, `AIRFLOW_ADMIN_PASSWORD`, `LITELLM_MASTER_KEY` |
| Image | `localhost/ailab-pipelines:2026-12-09`, built on the server from `apache/airflow:3.3.2` |
| Databases | `airflow` and `lab` in [PostgreSQL](postgres.md) |

Pipelines can call the gateway at `http://ailab-litellm:4000/v1` on `ailab-net`.

## The starter pipeline

A worked example in `examples/starter-pipeline/`: it loads 100 public posts with dlt, transforms and tests them with dbt, embeds them through LiteLLM into pgvector, and answers questions from a notebook. See its [README](../../examples/starter-pipeline/README.md). It needs PostgreSQL, the LLM gateway, JupyterLab and Pipelines; Langfuse is optional.

```bash
./examples/starter-pipeline/deploy.sh
```

**The starter pipeline has not been run on a real server.**

## Swap or extend

- **Add a DAG:** copy a Python file into the `ailab-airflow-dags` volume. Do not write to the volume's folder on disk; use a helper container, as `deploy.sh` does. New DAGs show up after a few minutes.
- **Add a Python package:** edit `images/pipelines/requirements.in`, run `images/pipelines/lock.sh`, bump the image tag. See [Contributing](../../CONTRIBUTING.md#changing-an-image-version).
- **Write to `lab`:** it is a normal database with the `vector` extension.
- **A different executor** (Celery or Kubernetes): not set up.

## Backup and removal

- **Back up:** the PostgreSQL dump includes `airflow` and `lab`. The DAG and log volumes are saved too. *Unverified.*
- **Remove, keep data:** volumes and the built image stay.
- **Remove, delete everything:** deletes DAGs, logs and the image. The `airflow` and `lab` databases in PostgreSQL stay: no script drops databases, so drop them by hand if you want them gone.

## Common failures

| Symptom | Cause | Fix |
|---|---|---|
| "Airflow isn't healthy yet" | First-start migration still running | Wait, then `docker logs ailab-airflow-api` |
| Installer says PostgreSQL isn't running | It is required | Install and start it |
| Image build fails | Download or disk | Free space, run the installer again |
| Cannot sign in from your computer | `PIPELINES_URL` is `localhost` | Set it to the server's address, run the installer again |
| A new DAG does not show | The DAG processor has not scanned yet | Wait a few minutes |
| Out of memory | Four containers plus a task | More RAM, or stop other stacks |

## Production notes

- **LocalExecutor** runs tasks inside the scheduler container. A heavy task can starve Airflow. There is no worker pool.
- A single scheduler, and no high availability.
- Plain HTTP and one `admin` account.
- DAG files live in a volume, not in git. Treat that as a gap.
- See [Known limits for production](../guides/production-limits.md).
