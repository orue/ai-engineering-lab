# <img src="assets/logo/ailab-mark-dark.svg" alt="" width="36" height="36"> AI-LAB

![AI-LAB: a toolbox for AI engineers](assets/ai-lab-toolbox.png)

**A self-hosted toolbox for AI engineers.** Pick the tools you want to learn or try (a database with vector search, an LLM gateway, notebooks, pipelines, tracing, monitoring), install them on one Ubuntu server with a single menu, and start building. When you're done with one, remove it, and its data too if you want.

```text
╭─ ◆ AI-LAB ──────────────────────────────────────────────── v0.3.0 · 9ec7b48 ─╮
│ ┌─┐ ┬    ┬  ┌─┐┌┐   Host     srv1 · 192.168.1.10 · Ubuntu 24.04.1 LTS        │
│ ├─┤ │ ── │  ├─┤├┴┐           cpu ▰▱▱▱▱ 3%  mem ▰▱▱▱▱ 8%  disk ▰▰▱▱▱ 24%      │
│ ┴ ┴ ┴    ┴─┘┴ ┴└─┘  Runtime  ● Docker 29.1.2 rootful                         │
╰────────────────────────────────────────────────── single server · up 12d 4h ─╯
```

## Why this exists

Cloud consoles hide the parts you need to understand, and a laptop can't hold a realistic AI stack. AI-LAB gives you the same building blocks on hardware you control, with no per-token bill and no account to open:

- **Learners** get a path from SQL to pipelines, a lakehouse, LLM apps and MLOps, on real tools. Each stack names the cloud service it stands in for (RDS, S3, Bedrock, MWAA, CloudWatch), so what you learn carries over.
- **Working AI engineers** get a bench for trying an idea in an afternoon: wire an agent to a local model, trace it, evaluate it, throw it away.
- **Small teams and home labs** can run a handful of these tools on one box. It is a lab first; read the [known limits](docs/guides/production-limits.md) before you rely on it.

The containers (Docker Compose) are only how the tools are packaged. You work with the tools.

## What's in the box

| Phase | Tools you can install today | Stands in for |
|---|---|---|
| **SQL** | PostgreSQL 17 with pgvector, pgAdmin, Metabase, MongoDB | RDS, Cloud SQL, QuickSight, DocumentDB |
| **Pipelines** | Airflow 3 with dbt and dlt, n8n | MWAA, Cloud Composer, Step Functions |
| **Streaming** | Kafka 4, Kafka Connect with Debezium, Kafka UI | MSK, DMS |
| **Lakehouse** | Garage (S3-compatible object storage), Iceberg tables with Lakekeeper, Trino and Spark | S3, GCS, Glue, Athena, EMR |
| **AI** | Ollama and LiteLLM (one OpenAI-compatible API), JupyterLab with LangGraph, Pydantic AI, MCP and Ragas, Langfuse, Open WebUI, Qdrant, vLLM on an NVIDIA GPU | Bedrock, SageMaker Studio, LangSmith, Pinecone |
| **MLOps** | Prometheus, Loki and Grafana, plus an agent for every server; MLflow; ZenML; Forgejo with Actions | CloudWatch, SageMaker, SageMaker Pipelines, GitHub |
| **Map** | A dashboard of the catalog and what's installed | Cloud console |

See [all stacks](docs/STACKS.md).

Nothing needs a GPU or an API key except vLLM. The install menu shows what fits in the server's RAM; the catalog's estimates are in [docs/STACKS.md](docs/STACKS.md).

## Try it in five minutes

AI-LAB runs on a server at home or on a VPS from any major cloud (AWS, Google Cloud, Azure, DigitalOcean, Hetzner and others): anything with Ubuntu 24.04+ and systemd, on x86_64 or arm64. On a cloud VM it publishes ports on `127.0.0.1` only, so you reach the tools through an SSH tunnel ([security notes](docs/SECURITY-NOTES.md)).

**Starting from a fresh Ubuntu install?** Set up the host first (admin user, SSH keys, root login disabled, automatic security updates) with [ubuntu-server-configuration](https://github.com/orue/ubuntu-server-configuration). Then, as a normal user with `sudo`:

```bash
git clone https://github.com/orue/ai-engineering-lab.git
cd ai-engineering-lab
./ai-engineering-lab.sh
```

Then: **Edit settings (.env)** → **Install all stacks for this server** → pick the stacks you want (what each needs is added). When it finishes:

- Open JupyterLab at `http://<server>:8888` and run `work/quickstart.ipynb`: a chat call to a local model, Parquet in object storage, an Iceberg table.
- Call the gateway from any OpenAI client at `http://<server>:4000/v1`.
- Open the dashboard at `http://<server>:8090` to see the map.

Full walkthrough: [Getting started](docs/guides/getting-started.md).

## Things to build

- **Ask your own data.** Load a dataset, transform it with dbt, embed it into pgvector and answer questions over it: the [starter pipeline](examples/starter-pipeline/README.md).
- **Give an agent your lab.** Connect Claude Code or any MCP client to a read-only server over your data and your stacks: the [MCP lab server](examples/mcp-lab-server/README.md).
- **Trace and score an LLM app.** Send calls through the gateway and read the traces, costs and evaluations in Langfuse.
- **Swap models without touching code.** Change `OLLAMA_DEFAULT_MODEL`, reinstall, and your notebook keeps working.
- **Watch it run.** Four Grafana dashboards for hosts, containers, GPU and the lab's stacks.

The [learning path](docs/guides/learning-path.md) strings these into a route from SQL to MLOps.

## Honest status

This is v0.3. Four stacks (PostgreSQL, object storage, LLM gateway, JupyterLab) are verified on a real server with rootful Docker. The dashboard is not verified since its rewrite. Rootless Docker, arm64, GPUs, backup and restore, multi-server and four newer stacks are written and unit-tested but not yet confirmed on hardware. [What's verified](docs/guides/status.md) says exactly where things stand, and trying an unverified piece and reporting back is one of the most useful contributions.

## Go deeper

| | |
|---|---|
| **Use it** | [Getting started](docs/guides/getting-started.md) · [Learning path](docs/guides/learning-path.md) · [Stacks](docs/STACKS.md) · [Menu reference](docs/MENU.md) |
| **Run it** | [Operating the lab](docs/guides/operating-the-lab.md) · [Operations reference](docs/OPERATIONS-REFERENCE.md) · [Accessing the lab](docs/guides/accessing-the-lab.md) · [Troubleshooting](docs/guides/troubleshooting.md) · [Backups](docs/BACKUP.md) |
| **Understand it** | [Architecture](docs/ARCHITECTURE.md) · [Container runtime (Docker)](docs/CONTAINER-RUNTIME.md) · [Several servers](docs/MULTI-SERVER.md) · [Requirements](docs/REQUIREMENTS.md) |
| **Trust it** | [Security notes](docs/SECURITY-NOTES.md) · [Known limits for production](docs/guides/production-limits.md) · [What's verified](docs/guides/status.md) |

Every guide is indexed in [docs/README.md](docs/README.md).

## Contribute

The most valuable help right now:

- **Verify.** Run a stack on your hardware, rootless Docker, arm64 or a GPU, and tell us what happened ([checklist](docs/SERVER-TEST-CHECKLIST.md)).
- **Add a stack.** None is planned right now: propose one in an issue. [CONTRIBUTING.md](CONTRIBUTING.md) has the checklist.
- **Write a lesson.** A notebook or pipeline in `examples/` that teaches one thing well.
- **Report what confused you.** Docs that make a newcomer stumble are bugs.

Please read the [code of conduct](CODE_OF_CONDUCT.md). Security problems go through the private process in [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE)
