# Stacks

What you can install, what each stack is for, and what to open once Tier 1 is up. Every stack runs on either container runtime, with the same container, volume and network names, all prefixed `ailab-`.

The catalog has 20 stacks in three tiers, all of which can be installed.

| Tier | Stacks |
|---|---|
| **1: minimum** | PostgreSQL, Object storage, LLM gateway, JupyterLab, Dashboard |
| **2: recommended** | Langfuse, Pipelines (Airflow + dbt), Monitoring, Monitoring agent |
| **Optional** | Metabase, n8n, Open WebUI, Qdrant, MongoDB, Streaming, MLflow, Forgejo, Lakehouse, vLLM, ZenML |

Tier 1 needs no GPU and no API keys. By the catalog's estimates it uses about 12 GB of RAM, so plan on a 16 GB server; an 8 GB one gets **Tier 1 lite** (a smaller model, no JupyterLab), and a 4 GB one only the data stacks and the dashboard.

| Stack | Containers | Ports | What it is | Cloud equivalent |
|---|---|---|---|---|
| **PostgreSQL** | ailab-postgres, ailab-pgadmin | 5432, 5050 | PostgreSQL 17 with pgvector and `pg_stat_statements`, plus the pgAdmin web interface | RDS / Cloud SQL |
| **Object storage** | ailab-garage | 3900 (S3), 3903 (admin, `127.0.0.1` only) | Single-node Garage with the buckets `lakehouse`, `mlflow` and `langfuse`, or [your own S3 provider](OBJECT-STORAGE.md) | S3 / GCS |
| **LLM gateway** | ailab-ollama, ailab-litellm | 4000 | Ollama runs the models (CPU, or an NVIDIA GPU when the container toolkit is set up); LiteLLM is the one OpenAI-compatible API apps call. Ollama isn't published | Bedrock / Azure OpenAI |
| **JupyterLab** | ailab-jupyter | 8888 | DuckDB, dlt, Polars, LangGraph, Pydantic AI, MCP, Ragas, psycopg and an OpenAI client already pointed at LiteLLM, in an image built on the server from a locked package list | SageMaker Studio |
| **Langfuse** | ailab-langfuse-web, ailab-langfuse-worker, ailab-clickhouse, ailab-valkey | 3001 | Langfuse 4: traces, costs and evaluations of every LLM call. Data goes to PostgreSQL (a `langfuse` database), ClickHouse, Valkey and the `langfuse` bucket of object storage. Installing it creates the `ai-lab` project with keys in `.env` and points LiteLLM at it. Admin login `admin@ailab.local`, password `LANGFUSE_ADMIN_PASSWORD` in `.env`; on a LAN set `LANGFUSE_URL` | LangSmith |
| **Pipelines** | ailab-airflow-api, ailab-airflow-scheduler, ailab-airflow-dag-processor, ailab-airflow-triggerer | 8085 | Airflow 3 (LocalExecutor) in an image built on the server with dbt Core (PostgreSQL adapter), dlt and Cosmos from a locked package list. Metadata is in PostgreSQL (an `airflow` database); pipelines write to a `lab` database with pgvector. Admin password: `AIRFLOW_ADMIN_PASSWORD` in `.env`. [Starter project](../examples/starter-pipeline/) and [MCP server](../examples/mcp-lab-server/) | MWAA / Cloud Composer |
| **Dashboard** | ailab-dashboard | 8090 | The catalog by tier and phase: what is installed, RAM budget, what to install next | Cloud console |
| **Monitoring** | ailab-prometheus, ailab-loki, ailab-grafana | 9090, 3100, 3000 | Prometheus (15 days of metrics), Loki (7 days of logs) and Grafana with four provisioned dashboards: Hosts, Containers, GPU, Lab stacks. Grafana's admin password is `GF_SECURITY_ADMIN_PASSWORD` in `.env`. Prometheus and Loki have no password: keep them on a private network | CloudWatch |
| **Monitoring agent** | ailab-node-exporter, ailab-cadvisor, ailab-alloy (+ ailab-gpu-exporter with an NVIDIA GPU) | 9100, 9180, 9835 | Runs on **every** server, never placed or migrated: host and container metrics (cAdvisor reads the cgroups; no container mounts the Docker or Podman socket) and the lab's container logs from the journal to Loki | CloudWatch agent |
| **Metabase** | ailab-metabase | 3002 | Charts and dashboards over your data. Its own data is in PostgreSQL (a `metabase` database). Make the admin account in the browser on the first visit; until then the setup page is open to anyone who can reach it | QuickSight |
| **n8n** | ailab-n8n | 5678 | Visual workflow automation. Workflows and credentials are in PostgreSQL (an `n8n` database), encrypted with `N8N_ENCRYPTION_KEY` in `.env`: lose it and the credentials can't be read. Make the owner account on the first visit; on a LAN set `N8N_URL` | Step Functions |
| **Open WebUI** | ailab-open-webui | 8080 | A chat page for the models behind LiteLLM, with its master key. The first account made becomes the admin | none |
| **Qdrant** | ailab-qdrant | 6333, 6334 (gRPC) | A vector database with a web UI at `/dashboard`. API key: `QDRANT_API_KEY` in `.env` | OpenSearch / Pinecone |
| **MongoDB** | ailab-mongodb | 27017 | MongoDB 9.0, a document database. No web UI: use Compass or `mongosh` on your own computer. Login `admin`, password `MONGO_INITDB_ROOT_PASSWORD` in `.env`. Needs AVX (x86_64) or ARMv8.2 | DocumentDB |
| **Streaming** | ailab-kafka, ailab-kafka-connect, ailab-kafka-ui | 9092, 8083, 8086 | Kafka 4 (KRaft, one node), Kafka Connect with Debezium for change data capture from PostgreSQL, and Kafka UI (login `admin` / `KAFKA_UI_PASSWORD`). Turns on `wal_level=logical` in PostgreSQL | MSK + DMS |
| **MLflow** | ailab-mlflow | 5000 | Experiment tracking and a model registry, in an image built on the server. Runs and models in PostgreSQL (an `mlflow` database), files in the `mlflow` bucket. No login | SageMaker / Vertex AI |
| **Forgejo** | ailab-forgejo (+ ailab-forgejo-runner) | 3003, 2222 (SSH) | A Git server with Actions. Data in PostgreSQL (a `forgejo` database). Admin `FORGEJO_ADMIN_USER` / `FORGEJO_ADMIN_PASSWORD` in `.env`; sign-up is off. Actions need Podman or rootless Docker: rootful Docker gets no runner | GitHub + Actions |
| **Lakehouse** | ailab-lakekeeper, ailab-trino, ailab-spark (+ ailab-lakekeeper-migrate, which runs and exits) | 8181, 8082, 8087 | Iceberg tables in the `lakehouse` bucket. Lakekeeper is the catalog (a `lakekeeper` database in PostgreSQL), Trino runs SQL, Spark Connect runs DataFrame jobs (port 15002, from containers on the server only). No login on any of them. About 16 GB of RAM | Glue + EMR + Athena |
| **vLLM** | ailab-vllm | none | One model on an NVIDIA GPU with 8 GB or more, behind LiteLLM as the model `vllm`. The installer picks a model that fits the GPU (`VLLM_MODEL` in `.env`) | SageMaker endpoints |
| **ZenML** | ailab-zenml | 8237 | A server for ML pipelines, their runs and artifacts. Its data is in SQLite on its own volume (ZenML's server can't use PostgreSQL), artifacts in a `zenml` bucket. Admin `ZENML_ADMIN_USER` / `ZENML_ADMIN_PASSWORD` in `.env`. x86_64 only | SageMaker Pipelines |

Each stack has a guide in [docs/stacks/](stacks/), and [docs/guides/getting-started.md](guides/getting-started.md) walks through a first install. What has been tested on a real server is in [docs/guides/status.md](guides/status.md).

Each stack belongs to one learning phase: `1-database`, `2-pipelines`, `3-lakehouse`, `4-streaming`, `5-ai`, `6-mlops`. The Dashboard is in `platform`, which runs the lab and isn't a phase. The catalog (status, tier, phase, RAM, dependencies, skills, cloud equivalent, docs link) lives in `scripts/lib-ai-engineering-lab.sh`; `./scripts/catalog.sh` prints it as JSON.

**Tier 1 quick start:** run `./ai-engineering-lab.sh`, set up a runtime, then choose **Install all stacks for this server** and press Enter on the pre-selected Tier 1. Stacks install in dependency order. When it's done:

- Dashboard: `http://<server>:8090`
- JupyterLab: `http://<server>:8888` (token: `JUPYTER_TOKEN` in `.env`), then open `work/quickstart.ipynb`
- LiteLLM: `http://<server>:4000/v1`, model `default` (key: `LITELLM_MASTER_KEY` in `.env`); the one model pulled on first install is `OLLAMA_DEFAULT_MODEL` in `.env` (when unset, the installer picks `qwen3:4b-instruct-2507-q4_K_M`, `qwen3:1.7b` on a Tier 1 lite server, or `qwen3.5:4b-q4_K_M` with an NVIDIA GPU of 8 GB or more)
- pgAdmin: `http://<server>:5050` (login: `PGADMIN_DEFAULT_EMAIL` / `PGADMIN_DEFAULT_PASSWORD` in `.env`); the database is already registered, you enter its password when you connect
- Garage S3: `http://<server>:3900`, region `garage`, path-style addressing (settings: the `S3_*` variables in `.env`). To use your own S3-compatible provider instead, see [docs/OBJECT-STORAGE.md](OBJECT-STORAGE.md)

Secrets for Garage, LiteLLM and Jupyter are generated into `.env` the first time and kept after that. The first JupyterLab install builds its image, which downloads several gigabytes.

**Coming from an install made before the `ailab-` names?** The installers stop while the old deployment is there. Run `./scripts/reset.sh --leftovers`: it offers a backup of the old volumes, removes the old services, containers and files, and asks about each volume. **Data is not copied into the new volumes**; load what you want to keep yourself (for PostgreSQL, from a `pg_dumpall` dump).
