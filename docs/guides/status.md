# What's verified

Verified means it was installed and used on a real server. Unit tests and CI don't count, because they use no real runtime. Anything not marked verified may work, but nobody has confirmed it.

[SERVER-TEST-CHECKLIST.md](../SERVER-TEST-CHECKLIST.md) lists what still needs testing. A box there is ticked only when everything in its row has been tried, so `postgres` on Docker isn't ticked until pgAdmin has been tried, although PostgreSQL itself is verified.

## Stacks

| Stack | Docker (rootful) | Podman |
|---|---|---|
| [PostgreSQL + pgAdmin](../stacks/postgres.md) | PostgreSQL verified; pgAdmin not | Not verified |
| [Object storage](../stacks/object-storage.md) | Verified | Not verified (includes the Garage health-check fix) |
| [LLM gateway](../stacks/llm.md) | Verified | Not verified |
| [JupyterLab](../stacks/jupyter.md) | Verified | Not verified |
| [Dashboard](../stacks/dashboard.md) | Not verified since the rewrite | Verified, with several servers |
| [Langfuse](../stacks/langfuse.md) | Not verified | Not verified |
| [Pipelines](../stacks/pipelines.md) | Not verified | Not verified |
| [Monitoring](../stacks/monitoring.md) | Not verified | Not verified |
| [Monitoring agent](../stacks/monitoring-agent.md) | Not verified | Not verified |
| [Metabase](../stacks/metabase.md) | Not verified | Not verified |
| [n8n](../stacks/n8n.md) | Not verified | Not verified |
| [Open WebUI](../stacks/open-webui.md) | Not verified | Not verified |
| [Qdrant](../stacks/qdrant.md) | Not verified | Not verified |
| [MongoDB](../stacks/mongodb.md) | Not verified | Not verified |
| [Streaming](../stacks/streaming.md) | Not verified | Not verified |
| [MLflow](../stacks/mlflow.md) | Not verified | Not verified |
| [Forgejo](../stacks/forgejo.md) | Not verified | Not verified |
| [Lakehouse](../stacks/lakehouse.md) | Not verified | Not verified |
| [vLLM](../stacks/vllm.md) | Not verified | Not verified |

## Features

Not verified: rootless Docker, arm64, NVIDIA GPU, backup and restore, multi-server, switching runtimes, the starter pipeline, external S3 providers.

## Planned, no installer

ZenML. See [coming soon](../stacks/coming-soon.md).

## Help verify

If a stack works or fails for you, open an issue with your runtime, Ubuntu version, CPU architecture and RAM. For a failure, add `docker logs <container>` (Docker) or `journalctl --user -xeu <service>` (Podman).
