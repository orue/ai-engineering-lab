# What is verified

**For:** everyone. Read this before you rely on a stack.

**Verified** means it was installed and used on a real server. Unit tests and CI do not count: they use no real runtime. Anything not listed as verified may work, but nobody has confirmed it.

The source of truth for what still needs testing is [SERVER-TEST-CHECKLIST.md](../SERVER-TEST-CHECKLIST.md). The checklist has no boxes ticked yet, so this table follows the maintainer's report of the last server session, not the checklist.

## Stacks

| Stack | Docker (rootful) | Podman | Guide |
|---|---|---|---|
| PostgreSQL + CloudBeaver | Verified | Not verified | [postgres](../stacks/postgres.md) |
| Object storage (Garage) | Verified | Not verified (includes the Garage health-check change) | [object-storage](../stacks/object-storage.md) |
| LLM gateway | Verified | Not verified | [llm](../stacks/llm.md) |
| JupyterLab | Verified | Not verified | [jupyter](../stacks/jupyter.md) |
| Dashboard | Verified | Not verified | [dashboard](../stacks/dashboard.md) |
| Langfuse | Not verified | Not verified | [langfuse](../stacks/langfuse.md) |
| Pipelines | Not verified | Not verified | [pipelines](../stacks/pipelines.md) |
| Monitoring | Not verified | Not verified | [monitoring](../stacks/monitoring.md) |
| Monitoring agent | Not verified | Not verified | [monitoring-agent](../stacks/monitoring-agent.md) |

## Features

| Feature | Status |
|---|---|
| Rootless Docker | Not verified |
| arm64 servers | Not verified |
| NVIDIA GPU | Not verified |
| Backup and restore | Not verified |
| Multi-server | Not verified |
| External S3 provider | Only run against a second Garage. No real cloud provider |
| Starter pipeline | Not verified |
| Switching runtimes | Not verified |

## Coming soon

These are in the catalog but have **no installer**. They cannot be selected. See [coming soon](../stacks/coming-soon.md).

Lakehouse, Streaming, vLLM, Qdrant, MLflow, Metabase, Forgejo, n8n, Open WebUI, MongoDB, ZenML.

## Help us verify

If you run a stack on a server and it works, or fails, say so in an issue with your runtime, OS version, CPU architecture and RAM. For a failure add `docker logs <container>` (Docker) or `journalctl --user -xeu <service>` (Podman).
