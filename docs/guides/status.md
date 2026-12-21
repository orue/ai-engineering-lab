# What's verified

Verified means it was installed and used on a real server. Unit tests and CI don't count, because they use no real runtime. Anything not marked verified may work, but nobody has confirmed it.

[SERVER-TEST-CHECKLIST.md](../SERVER-TEST-CHECKLIST.md) lists what still needs testing. A box there is ticked only when everything in its row has been tried, so `postgres` on Docker isn't ticked until pgAdmin has been tried, although PostgreSQL itself is verified.

## Stacks

| Stack | Docker (rootful) |
|---|---|
| [PostgreSQL + pgAdmin](../stacks/postgres.md) | PostgreSQL verified; pgAdmin not |
| [Object storage](../stacks/object-storage.md) | Verified |
| [LLM gateway](../stacks/llm.md) | Verified |
| [JupyterLab](../stacks/jupyter.md) | Verified |
| [Dashboard](../stacks/dashboard.md) | Not verified since the rewrite |
| [Langfuse](../stacks/langfuse.md) | Not verified |
| [Pipelines](../stacks/pipelines.md) | Not verified |
| [Monitoring](../stacks/monitoring.md) | Not verified |
| [Monitoring agent](../stacks/monitoring-agent.md) | Not verified |
| [Metabase](../stacks/metabase.md) | Not verified |
| [n8n](../stacks/n8n.md) | Not verified |
| [Open WebUI](../stacks/open-webui.md) | Not verified |
| [Qdrant](../stacks/qdrant.md) | Not verified |
| [MongoDB](../stacks/mongodb.md) | Not verified |
| [Streaming](../stacks/streaming.md) | Not verified |
| [MLflow](../stacks/mlflow.md) | Not verified |
| [Forgejo](../stacks/forgejo.md) | Not verified |
| [Lakehouse](../stacks/lakehouse.md) | Not verified |
| [vLLM](../stacks/vllm.md) | Not verified |
| [ZenML](../stacks/zenml.md) | Not verified |

## Features

Not verified: rootless Docker, arm64, NVIDIA GPU, backup and restore, multi-server, the starter pipeline, external S3 providers.

## Help verify

If a stack works or fails for you, open an issue with your runtime, Ubuntu version, CPU architecture and RAM. For a failure, add `docker logs <container>`.
