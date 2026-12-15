# JupyterLab

**For:** learners (a place to run Python against the lab's database, storage and model), engineers (a notebook environment already wired to every Tier 1 service), production readers (see [Production notes](#production-notes)).

| | |
|---|---|
| Tier | 1: minimum (left out of Tier 1 lite) |
| Learning phase | 5-ai |
| RAM (estimate) | about 3 GB (memory limit 3 GB) |
| Depends on | LLM gateway, PostgreSQL, Object storage |
| Needed by | the [starter pipeline](../../examples/starter-pipeline/README.md) example |
| Skills | Python, data analysis, agents, RAG evaluation |
| Cloud equivalent | SageMaker Studio |
| Verified on a real server | Docker: yes. Podman: no. NVIDIA GPU: no. External S3: no |

## What it is

**JupyterLab** is a web page where you write and run Python in **notebooks**: documents that mix code, results and notes. This one comes with the libraries a data and AI engineer uses.

| Area | Libraries |
|---|---|
| Data | DuckDB, Polars, dlt, `psycopg` (PostgreSQL) |
| Storage | `boto3`, `s3fs`, PyIceberg |
| LLM apps | the OpenAI client, LangGraph, Pydantic AI, MCP, Ragas |
| Base image | Jupyter's `scipy-notebook` (NumPy, pandas, matplotlib and so on) |

Versions are locked in `images/jupyter/requirements.lock`, so two installs get the same packages.

## Install

Install PostgreSQL, Object storage and the LLM gateway first. The menu adds them for you when you pick JupyterLab.

Menu: **Install a stack → JupyterLab**. Or:

```bash
./scripts/install-jupyter.sh
```

**This builds the image on your server** and downloads several gigabytes. The first install takes a while, and there is no registry to pull a ready image from. With a usable NVIDIA GPU it builds from a CUDA PyTorch base image instead.

The installer generates `JUPYTER_TOKEN` in `.env`, writes the gateway address and key for notebooks, copies the `S3_*` settings, and puts `work/quickstart.ipynb` in your work volume if it is not there.

## Check it works

```bash
./scripts/health.sh
```

Expect `ailab-jupyter` running and healthy.

Then open the quickstart:

1. Go to `http://<server>:8888`.
2. Enter the token, which is `JUPYTER_TOKEN` in `.env`.
3. Open `work/quickstart.ipynb` and run it from top to bottom.

Expect:
- the model to answer a short prompt;
- an object written to and read from the `lakehouse` bucket;
- DuckDB, Polars and fsspec to read the same Parquet file;
- an Iceberg table with 10 rows.

If every cell runs, the model, object storage and the Python libraries work together. It does not test PostgreSQL.

## Reach it

| What | Address | Credentials |
|---|---|---|
| JupyterLab | `http://<server>:8888` | `JUPYTER_TOKEN` in `.env` |

Open `.env` with the menu's **Edit settings (.env)**. Anyone with the token can run code on your server, so treat it like a password.

## How it connects

| | |
|---|---|
| Container | `ailab-jupyter` |
| Port | 8888 |
| Networks | `ailab-jupyter` (private) and `ailab-net` |
| Volume | `ailab-jupyter-work` mounted at `/home/jovyan/work`. Keep your notebooks here |
| `.env` keys | `JUPYTER_TOKEN`, `LAB_OPENAI_BASE_URL`, `LAB_OPENAI_API_KEY`, `S3_*` |
| Image | `localhost/ailab-jupyter:2026-12-03`, built on the server |
| Memory limit | 3 GB |

The wiring:
- **Model:** `OPENAI_BASE_URL` and `OPENAI_API_KEY` are set for you, so `OpenAI()` talks to [LiteLLM](llm.md) with no arguments. Use the model name `default`.
- **Storage:** `import ailab_storage as storage` gives configured clients for boto3, DuckDB, fsspec, Polars and PyIceberg, all from the `S3_*` settings. The same code works with an external S3 provider ([Object storage](../OBJECT-STORAGE.md#in-notebooks)).
- **Database:** use `psycopg` with host `ailab-postgres`, port 5432 and your `POSTGRES_*` values. The notebook does not set this up for you, and there is no ready helper for it.

## Swap or extend

- **Install another package for now:** `pip install <name>` in a notebook cell. It disappears when the container is recreated.
- **Install it for good:** add it to `images/jupyter/requirements.in`, run `images/jupyter/lock.sh` (needs Docker) and bump the image tag everywhere. See [Contributing](../../CONTRIBUTING.md#changing-an-image-version).
- **Keep your work:** only `~/work` survives a rebuild.
- **A newer quickstart:** a server that already has the notebook keeps its old copy. Rename or delete it and run the installer again.

## Backup and removal

- **Back up:** the `ailab-jupyter-work` volume holds your notebooks. Menu **Back up now**. *Unverified.*
- **Remove, keep data:** your notebooks stay. The built image stays too.
- **Remove, delete everything:** deletes the notebooks and the image.

## Common failures

| Symptom | Cause | Fix |
|---|---|---|
| "The image build failed" | Download or disk problem | Free disk space, check the network, run the installer again |
| Login page asks for a token | Token from `.env` is needed | Use `JUPYTER_TOKEN` |
| Model cells fail with a connection error | LLM gateway not running | `./scripts/health.sh`; start or install it |
| Storage cells fail | Object storage not installed, or its key is not in this `.env` | Install it, then run `./scripts/install-jupyter.sh` again. On several servers copy `S3_ACCESS_KEY_ID` and `S3_SECRET_ACCESS_KEY` |
| Out of memory, kernel dies | 3 GB limit | Smaller data, or close other notebooks |
| Page does not open from your computer | Publish address or firewall | [Accessing the lab](../guides/accessing-the-lab.md) |

## Production notes

- A notebook server is remote code execution by design. The token is its only protection, over plain HTTP.
- It holds your LiteLLM key and your S3 key in its environment.
- It is a development tool. Run production pipelines with [Pipelines](pipelines.md) or your own scheduler, not from a notebook.
- See [Known limits for production](../guides/production-limits.md).
