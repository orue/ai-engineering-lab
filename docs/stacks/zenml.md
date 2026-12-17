# ZenML

<!-- cspell:words zenml zenmldocker kwargs -->

Runs ML pipelines as steps and keeps a record of each run: which steps ran, what each one made (artifacts), and which code and settings it used. You write the pipeline in Python; the server stores the history and shows it in a web UI.

**Not verified on a real server.** This page follows the installer and definitions, and a local Docker run, not a run on the lab's server.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | optional / 6-mlops |
| You learn | ML pipelines, artifact tracking |
| RAM | about 400 MB (capped at 1 GB) |
| Depends on | object storage |
| Works with | JupyterLab (run pipelines from notebooks) |
| Cloud equivalent | SageMaker Pipelines |
| CPU | x86_64 only (no arm64 image) |

One container, `ailab-zenml`.

## Install

Object storage first. Then **Install a stack → ZenML**, or:

```bash
./scripts/install-zenml.sh
```

It creates a `zenml` bucket in Garage (`S3_BUCKET_ZENML` in `.env`), adds `ZENML_ADMIN_USER`, `ZENML_ADMIN_PASSWORD`, `ZENML_SECRETS_KEY` and `ZENML_JWT_SECRET` to `.env`, and starts the server. The first start creates the admin account.

ZenML keeps its data in SQLite on its own volume, not in the lab's PostgreSQL: the ZenML server supports only MySQL and SQLite.

## Check it

```bash
./scripts/health.sh
```

`ailab-zenml` should be running. Then open ZenML and log in as `admin` with `ZENML_ADMIN_PASSWORD` from `.env`.

## Connect

Address: `http://localhost:8237`, or `http://<server>:8237` from another computer.

Changing `ZENML_ADMIN_PASSWORD` in `.env` after the first start does nothing. Change the password in ZenML's settings.

## Run a pipeline from JupyterLab

The JupyterLab image doesn't have ZenML. Open a terminal in JupyterLab (File → New → Terminal) and install the client, the same version as the server:

```bash
pip install -q "zenml==0.99.0" "s3fs>2022.3.0,!=2025.3.1" boto3
```

Log in:

```bash
zenml login http://ailab-zenml:8080
```

It prints a link starting with `http://ailab-zenml:8080/devices/verify?...`. Your browser can't open that name: copy the link, change `ailab-zenml:8080` to `<server>:8237`, open it, log in and click **Authorize**. The terminal then says it's logged in.

ZenML needs a project folder. In the same terminal:

```bash
cd ~/work && zenml init
```

### Keep artifacts in Garage

Out of the box, artifacts go to a folder inside JupyterLab's container. Register the `zenml` bucket instead, once. JupyterLab already has the S3 key in its environment:

```bash
zenml secret create garage \
  --aws_access_key_id="$S3_ACCESS_KEY_ID" \
  --aws_secret_access_key="$S3_SECRET_ACCESS_KEY"
zenml artifact-store register garage --flavor=s3 --path="s3://$S3_BUCKET_ZENML" \
  --authentication_secret=garage \
  --client_kwargs="{\"endpoint_url\": \"$S3_ENDPOINT\", \"region_name\": \"$S3_REGION\"}"
zenml stack register lab -a garage -o default --set
```

The key is kept encrypted in ZenML (with `ZENML_SECRETS_KEY`), so other clients get it from the server.

### A first pipeline

In a notebook in `~/work`, restart the kernel (so it sees the login), then:

```python
from zenml import pipeline, step

@step
def make_numbers() -> list[int]:
    return [1, 2, 3]

@step
def add_up(numbers: list[int]) -> int:
    return sum(numbers)

@pipeline
def hello():
    add_up(make_numbers())

run = hello()
run.steps["add_up"].output.load()
```

It returns `6`. Open ZenML → **Pipelines** → **hello** to see the run, its two steps and their artifacts.

The steps run in JupyterLab's container (the `default` orchestrator); the server only keeps the record. `pip install` and the login are lost when JupyterLab's container is recreated; run them again.

## How it fits

- Port 8237 on the server, 8080 in the container. Networks `ailab-zenml` and `ailab-net`, so JupyterLab reaches it as `ailab-zenml:8080` and it reaches Garage by name.
- Image `docker.io/zenmldocker/zenml-server:0.99.0`, amd64 only.
- Volume `ailab-zenml-data` holds the SQLite database: pipelines, runs, stacks, users and secrets.
- Artifacts are written to the bucket by the client that runs the steps. The server reads them to show previews.
- Settings are written from `.env` into `zenml.env` on each install and update. Edit `.env`, not that file.
- Usage reporting to ZenML is off on the server. For the client, set `ZENML_ANALYTICS_OPT_IN=false` in the terminal, or run `zenml analytics opt-out`.

## Back up and remove

Back up `ailab-zenml-data` together with `.env`: without `ZENML_SECRETS_KEY` the restored secrets can't be read. The backup copies the SQLite file while ZenML runs; for a copy you can trust, run it when no pipeline is running, or stop ZenML first. Artifacts are in the `zenml` bucket, in Garage's volumes. Untested restore.

Delete everything removes the container and volume, not the bucket or its contents.

## When it breaks

| Problem | Fix |
|---|---|
| "ZenML isn't healthy yet" | `docker logs ailab-zenml` or `journalctl --user -u ailab-zenml.service` |
| "ZenML's server image is published for x86_64 only" | No arm64 image exists. Use an x86_64 server |
| "ZENML_SECRETS_KEY is missing from .env" | Put it back from a backup of `.env` |
| The login link doesn't open | Change `ailab-zenml:8080` in it to `<server>:8237` |
| "Unable to determine source root" | Run `zenml init` in the notebook's folder, restart the kernel |
| Step fails writing an artifact | The S3 key or bucket. Check `zenml artifact-store describe garage` and `S3_*` in `.env` |

## For production

Plain HTTP. Put it behind a proxy with TLS before anyone outside your LAN can reach it, and use a service account's API key (`zenml login --api-key`) for automated runs. See [Known limits](../guides/production-limits.md).
