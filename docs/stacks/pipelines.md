# Pipelines (Airflow + dbt)

Airflow runs your data jobs on a schedule or on demand. A job is a DAG: a Python file listing tasks and which must finish before which. This stack runs Airflow 3 with the LocalExecutor, which means tasks run inside the scheduler's container.

The image is built on your server and adds dbt Core (PostgreSQL adapter), dlt for loading data, and Cosmos, which runs dbt projects as Airflow tasks.

**Not verified on a real server.** This page follows the installer and definitions, not a real run.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 2 (recommended) / 2-pipelines |
| You learn | Orchestration (running jobs in order, on a schedule), dbt, data pipelines |
| RAM | about 4 GB |
| Depends on | PostgreSQL |
| Works with | JupyterLab, LLM gateway, Langfuse (for the starter pipeline) |
| Cloud equivalent | MWAA / Cloud Composer |

Four containers: `ailab-airflow-api`, `-scheduler`, `-dag-processor` and `-triggerer`.

## Install

PostgreSQL first. Then **Install a stack → Pipelines**, or:

```bash
./scripts/install-pipelines.sh
```

It builds the image, creates two databases in PostgreSQL (`airflow` for Airflow itself, `lab` for your pipelines, with pgvector), generates the keys and admin password in `.env`, and starts the containers. The first start migrates the database and can take a few minutes.

## Check it

```bash
./scripts/health.sh
```

All four services should be running. A healthy service has a green dot and a ✓ by `health`; one with a published port also has a ✓ by the port. `-` means there's nothing to check. Open Airflow and sign in as `admin`.

## Connect

Address: `PIPELINES_URL` in `.env`, default `http://localhost:8085`. Login: `admin` and `AIRFLOW_ADMIN_PASSWORD`. For other computers, set `PIPELINES_URL` to the server's address and run the installer again.

Your pipelines write to the `lab` database: role `lab`, password `LAB_DB_PASSWORD`.

## How it fits

- Port 8085. Networks `ailab-pipelines` and `ailab-net`. Pipelines can call the gateway at `http://ailab-litellm:4000/v1`.
- Volumes `ailab-airflow-dags` and `ailab-airflow-logs`.
- Image `localhost/ailab-pipelines:2026-12-09`, built from `apache/airflow:3.3.2`.

## Starter pipeline

`examples/starter-pipeline/` loads 100 public posts with dlt, transforms and tests them with dbt, embeds them through LiteLLM into pgvector, and answers questions from a notebook. It needs PostgreSQL, the LLM gateway, JupyterLab and Pipelines. Langfuse is optional.

```bash
./examples/starter-pipeline/deploy.sh
```

Follow its [README](../../examples/starter-pipeline/README.md) from there. It has not been run on a real server.

## Add DAGs and packages

Copy DAG files into the `ailab-airflow-dags` volume through a helper container, as `deploy.sh` does. Don't write to the volume's folder on disk. New DAGs show up after a few minutes.

For a new Python package, edit `images/pipelines/requirements.in`, run `images/pipelines/lock.sh` and bump the image tag ([Contributing](../../CONTRIBUTING.md#changing-an-image-version)).

## Back up and remove

The PostgreSQL dump includes `airflow` and `lab`. The DAG and log volumes are saved too. Untested restore.

Delete everything removes the volumes and the image, not the two databases. No script drops databases.

## When it breaks

| Problem | Fix |
|---|---|
| "Airflow isn't healthy yet" | Probably still migrating. Wait, then `docker logs ailab-airflow-api` |
| "PostgreSQL isn't running" | Install and start it |
| Image build fails | Free disk space, run the installer again |
| Can't sign in from your computer | `PIPELINES_URL` is still `localhost` |
| A new DAG doesn't show | The DAG processor hasn't scanned yet. Wait a few minutes |
| Out of memory | Four containers plus a task need RAM. Stop other stacks |

## For production

LocalExecutor means a heavy task can starve the scheduler, and there's one scheduler with no failover (nothing takes over if it stops). DAG files live in a volume, not in git. One `admin` account, plain HTTP. See [Known limits](../guides/production-limits.md).
