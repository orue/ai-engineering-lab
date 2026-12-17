# MLflow

<!-- cspell:words pathlib -->

Keeps a record of your training runs: the parameters you tried, the metrics you got, and the files each run made. Good runs can go into a model registry, with versions.

**Not verified on a real server.** This page follows the installer and definitions, and a local Docker run, not a run on the lab's server.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | optional / 6-mlops |
| You learn | Experiment tracking, model registry |
| RAM | about 600 MB (capped at 1 GB) |
| Depends on | PostgreSQL, object storage |
| Works with | JupyterLab, Pipelines (log runs from notebooks and tasks) |
| Cloud equivalent | SageMaker / Vertex AI |

One container, `ailab-mlflow`.

## Install

PostgreSQL and object storage first. Then **Install a stack → MLflow**, or:

```bash
./scripts/install-mlflow.sh
```

It creates an `mlflow` database and role in PostgreSQL, adds `MLFLOW_DB_PASSWORD` to `.env`, builds the image (a few minutes the first time) and starts it. Runs and registered models go in the database. Files a run logs (artifacts) go in the `mlflow` bucket in object storage (`S3_BUCKET_MLFLOW` in `.env`).

## Check it

```bash
./scripts/health.sh
```

`ailab-mlflow` should be running. A healthy service has a green dot and a ✓ by `health` and by the port. Then open MLflow.

## Connect

Address: `http://localhost:5000`, or `http://<server>:5000` from another computer.

**There's no login.** Anyone who can reach port 5000 can read, change and delete runs.

## Log a run from JupyterLab

The JupyterLab image doesn't have MLflow yet. Install the client in a notebook cell, the same version as the server:

```python
%pip install -q mlflow-skinny==3.18.1
```

Then:

```python
import mlflow
import pathlib

mlflow.set_tracking_uri("http://ailab-mlflow:5000")
mlflow.set_experiment("first-steps")

with mlflow.start_run():
    mlflow.log_param("model", "baseline")
    mlflow.log_metric("accuracy", 0.91)
    pathlib.Path("notes.txt").write_text("first try\n")
    mlflow.log_artifact("notes.txt")
```

Open MLflow, click **first-steps**, and the run is there with its parameter, metric and file. Log a few runs with different values, select them and click **Compare**.

MLflow on another server: use `http://<server>:5000` instead of `ailab-mlflow:5000`.

The notebook needs no S3 key: files go through MLflow, which writes them to the bucket. `%pip install` is lost when JupyterLab's container is recreated; run the cell again.

## How it fits

- Port 5000. Networks `ailab-mlflow` and `ailab-net`, so it reaches PostgreSQL and Garage by name, and JupyterLab reaches it as `ailab-mlflow`.
- Image `localhost/ailab-mlflow:3.18.1`, built on the server from `images/mlflow/`: the official `ghcr.io/mlflow/mlflow:v3.18.1` plus the PostgreSQL driver and boto3, which the official image lacks.
- Volume `ailab-mlflow-data`, MLflow's working folder. Nothing you need is kept there.
- Settings are written from `.env` into `mlflow.env` on each install and update. Edit `.env`, not that file.
- MLflow's job runner (GenAI scorers, prompt optimization) is off. It needs over 1 GB more.
- MLflow answers only to the host names it knows (against DNS rebinding): `localhost`, private IP addresses, `ailab-mlflow`, and this server's name and `<name>.local`. Opening it by another name, like a DNS name or a VPN address (Tailscale's `100.x`), gives "Invalid Host header". Add it to `MLFLOW_ALLOWED_HOSTS` in `.env`, comma-separated (`*` is a wildcard, e.g. `mlflow.example.com,100.*`), and run the installer again.

## Back up and remove

Runs and the model registry are in the `mlflow` database, which is in the PostgreSQL dump. The files are in the `mlflow` bucket, in Garage's volumes. Untested restore.

Delete everything removes the container and volume, not the `mlflow` database or the bucket's contents. Drop the database by hand if you want it gone.

## When it breaks

| Problem | Fix |
|---|---|
| "MLflow isn't healthy yet" | `docker logs ailab-mlflow` or `journalctl --user -u ailab-mlflow.service` |
| "PostgreSQL isn't running" | Install and start it |
| "Object storage isn't set up" | Install object storage first |
| "Invalid Host header" in the browser | Add the name you use to `MLFLOW_ALLOWED_HOSTS` (see How it fits) |
| Logging a file fails, runs work | The S3 key or bucket. Check `S3_*` in `.env`, then the logs |
| `No module named mlflow` in a notebook | Run the `%pip install` cell |

## For production

Plain HTTP and no login. Put it behind a proxy with authentication before anyone outside your LAN can reach it. See [Known limits](../guides/production-limits.md).
