# JupyterLab

A web page where you write and run Python in notebooks. This one comes with the libraries a data and AI engineer uses, already pointed at the lab's model, storage and database.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 1 (minimum, not in Tier 1 lite) / 5-ai |
| You learn | Python data analysis, agents, evaluating RAG (answering from your own documents) |
| RAM | about 3 GB (hard limit 3 GB) |
| Depends on | LLM gateway, PostgreSQL, Object storage |
| Cloud equivalent | SageMaker Studio |
| Verified | Docker yes. Podman, NVIDIA GPU and external S3 no |

## What's inside

DuckDB, Polars, dlt, `psycopg`, `boto3`, `s3fs`, PyIceberg, the OpenAI client, LangGraph, Pydantic AI, MCP and Ragas, on top of Jupyter's `scipy-notebook` image. Versions are locked in `images/jupyter/requirements.lock`.

## Install

Menu: **Install a stack → JupyterLab**, or:

```bash
./scripts/install-jupyter.sh
```

**The image is built on your server**, and the first build downloads several gigabytes. With a usable NVIDIA GPU it builds from a CUDA PyTorch image instead.

The installer generates `JUPYTER_TOKEN`, writes the gateway address and key for notebooks, and puts `work/quickstart.ipynb` in your work volume if it isn't there.

## Check it

Open `http://<server>:8888`, enter `JUPYTER_TOKEN` from `.env`, open `work/quickstart.ipynb` and run it top to bottom. It should:

- get a short answer from the model,
- write and read an object in the `lakehouse` bucket,
- read the same Parquet file with DuckDB and Polars,
- create an Iceberg table with 10 rows.

That covers the model, object storage and the libraries. It doesn't touch PostgreSQL.

Treat the token like a password: anyone with it can run code on your server.

## How it fits

- Container `ailab-jupyter`, port 8888, networks `ailab-jupyter` and `ailab-net`.
- Volume `ailab-jupyter-work` is your `~/work`. Keep notebooks there.
- Image `localhost/ailab-jupyter:2026-12-03`, built here.
- `OPENAI_BASE_URL` and `OPENAI_API_KEY` are set for you, so `OpenAI()` talks to [LiteLLM](llm.md) with no arguments. Use the model name `default`.
- `import ailab_storage as storage` gives configured clients for boto3, DuckDB, fsspec, Polars and PyIceberg from the `S3_*` settings ([how](../OBJECT-STORAGE.md#in-notebooks)).
- For PostgreSQL use `psycopg` with host `ailab-postgres`, port 5432 and your `POSTGRES_*` values. There's no helper for it yet.

## Add packages

`pip install <name>` in a cell works until the container is recreated. To keep a package, add it to `images/jupyter/requirements.in`, run `images/jupyter/lock.sh` (needs Docker) and bump the image tag ([Contributing](../../CONTRIBUTING.md#changing-an-image-version)).

A server that already has the quickstart keeps its old copy. Rename or delete it and run the installer to get the new one.

## Back up and remove

The work volume holds your notebooks, so **Back up now** matters here (untested on a real server). Keep data keeps them and the image. Delete everything removes both.

## When it breaks

| Problem | Fix |
|---|---|
| Image build fails | Free disk space, check the network, run the installer again |
| Model cells fail to connect | The LLM gateway isn't running. Check `./scripts/health.sh` |
| Storage cells fail | Object storage isn't installed, or its key isn't in this server's `.env`. Install it, run the installer again |
| Kernel dies | The 3 GB limit. Use less data |
| Page won't open from your computer | [Accessing the lab](../guides/accessing-the-lab.md) |

## For production

A notebook server is remote code execution with a token over plain HTTP, and it holds your LiteLLM and S3 keys. Run production jobs with [Pipelines](pipelines.md), not notebooks. See [Known limits](../guides/production-limits.md).
