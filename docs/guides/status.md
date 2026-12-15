# What's verified

Verified means it was installed and used on a real server. Unit tests and CI don't count, because they use no real runtime. Anything not marked verified may work, but nobody has confirmed it.

[SERVER-TEST-CHECKLIST.md](../SERVER-TEST-CHECKLIST.md) lists what still needs testing. None of its boxes are ticked, so this page follows the maintainer's report of the last server session.

## Stacks

| Stack | Docker (rootful) | Podman |
|---|---|---|
| [PostgreSQL + CloudBeaver](../stacks/postgres.md) | Verified | Not verified |
| [Object storage](../stacks/object-storage.md) | Verified | Not verified (includes the Garage health-check fix) |
| [LLM gateway](../stacks/llm.md) | Verified | Not verified |
| [JupyterLab](../stacks/jupyter.md) | Verified | Not verified |
| [Dashboard](../stacks/dashboard.md) | Verified | Not verified |
| [Langfuse](../stacks/langfuse.md) | Not verified | Not verified |
| [Pipelines](../stacks/pipelines.md) | Not verified | Not verified |
| [Monitoring](../stacks/monitoring.md) | Not verified | Not verified |
| [Monitoring agent](../stacks/monitoring-agent.md) | Not verified | Not verified |

## Features

Not verified: rootless Docker, arm64, NVIDIA GPU, backup and restore, multi-server, switching runtimes, the starter pipeline. An external S3 provider has only been tried against a second Garage, not a cloud service.

## Planned, no installer

Lakehouse, Streaming, vLLM, Qdrant, MLflow, Metabase, Forgejo, n8n, Open WebUI, MongoDB and ZenML. See [coming soon](../stacks/coming-soon.md).

## Help verify

If a stack works or fails for you, open an issue with your runtime, Ubuntu version, CPU architecture and RAM. For a failure, add `docker logs <container>` (Docker) or `journalctl --user -xeu <service>` (Podman).
