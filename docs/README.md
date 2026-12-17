# Documentation

Guides for the lab. Start with the project [README](../README.md) for what it is and why, then [Getting started](guides/getting-started.md).

## Who these are for

| You are | Start with | In each stack guide |
|---|---|---|
| Learning, and want a server to practice on | [Getting started](guides/getting-started.md), then the [learning path](guides/learning-path.md) | Read top to bottom |
| An AI engineer trying ideas | [Getting started](guides/getting-started.md), then [stacks](STACKS.md) | How it fits: ports, `.env` keys, container names |
| Deploying for others, in-house or in the cloud | [Known limits for production](guides/production-limits.md). The lab isn't production-ready | For production |

## Start here

| Guide | What it covers |
|---|---|
| [guides/getting-started.md](guides/getting-started.md) | Server sizes, choosing Podman or Docker, the first install end to end, and the menu |
| [guides/learning-path.md](guides/learning-path.md) | A route through the six learning phases, using what is installable today |
| [guides/accessing-the-lab.md](guides/accessing-the-lab.md) | LAN, SSH tunnels, the publish address, firewalls and known gotchas |
| [access/README.md](access/README.md) | The commands to reach each stack from macOS and Windows |
| [guides/operating-the-lab.md](guides/operating-the-lab.md) | Health, updates, backups, switching runtimes, several servers, removal |
| [guides/troubleshooting.md](guides/troubleshooting.md) | Symptoms and fixes |
| [guides/status.md](guides/status.md) | What has been verified on a real server and what has not |
| [guides/production-limits.md](guides/production-limits.md) | Known limits for production use |

## Stack guides

| Stack | Guide |
|---|---|
| PostgreSQL + pgAdmin | [stacks/postgres.md](stacks/postgres.md) |
| Object storage (Garage) | [stacks/object-storage.md](stacks/object-storage.md) |
| LLM gateway | [stacks/llm.md](stacks/llm.md) |
| JupyterLab | [stacks/jupyter.md](stacks/jupyter.md) |
| Dashboard | [stacks/dashboard.md](stacks/dashboard.md) |
| Langfuse | [stacks/langfuse.md](stacks/langfuse.md) |
| Pipelines (Airflow + dbt) | [stacks/pipelines.md](stacks/pipelines.md) |
| Monitoring | [stacks/monitoring.md](stacks/monitoring.md) |
| Monitoring agent | [stacks/monitoring-agent.md](stacks/monitoring-agent.md) |
| Metabase | [stacks/metabase.md](stacks/metabase.md) |
| n8n | [stacks/n8n.md](stacks/n8n.md) |
| Open WebUI | [stacks/open-webui.md](stacks/open-webui.md) |
| Qdrant | [stacks/qdrant.md](stacks/qdrant.md) |
| MongoDB | [stacks/mongodb.md](stacks/mongodb.md) |
| Streaming (Kafka + Debezium) | [stacks/streaming.md](stacks/streaming.md) |
| MLflow | [stacks/mlflow.md](stacks/mlflow.md) |
| Forgejo | [stacks/forgejo.md](stacks/forgejo.md) |
| Lakehouse (Lakekeeper, Trino, Spark) | [stacks/lakehouse.md](stacks/lakehouse.md) |
| vLLM | [stacks/vllm.md](stacks/vllm.md) |
| ZenML | [stacks/zenml.md](stacks/zenml.md) |
| Planned stacks | [stacks/coming-soon.md](stacks/coming-soon.md) |

## Reference

| Guide | What it covers |
|---|---|
| [STACKS.md](STACKS.md) | Every stack: tier, ports, what it is, its cloud equivalent, and what to open after the first install |
| [MENU.md](MENU.md) | Every menu option, the pinned header and the environment variables |
| [REQUIREMENTS.md](REQUIREMENTS.md) | OS, runtime and memory needs, supported environments, how the scan recommends stacks |
| [OPERATIONS-REFERENCE.md](OPERATIONS-REFERENCE.md) | Service, update, backup, firewall and uninstall commands by hand, and troubleshooting snippets |
| [SECURITY-NOTES.md](SECURITY-NOTES.md) | Where ports answer, passwords, `sudo`, secrets and the rootful Docker and UFW caveat |
| [ARCHITECTURE.md](ARCHITECTURE.md) | How a stack is deployed, the design, and the project structure |

## Container runtime

| Guide | What it covers |
|---|---|
| [CONTAINER-RUNTIME.md](CONTAINER-RUNTIME.md) | Podman or Docker: why only one runs at a time, checking both with runtime status, switching the active runtime with the stacks and their data, what doesn't carry over and moving data by hand, Docker and UFW, troubleshooting, removing a runtime, and updating the runtime or upgrading Ubuntu |
| [INSTALL-PODMAN.md](INSTALL-PODMAN.md) | Installing Podman 4.9+ with rootless support and Quadlet integration, with `./scripts/setup-podman.sh` or step by step |
| [AUTO-UPDATE.md](AUTO-UPDATE.md) | Updating images automatically with `podman auto-update` and a systemd timer (Podman only) |

## Access and networking

| Guide | What it covers |
|---|---|
| [LAN-ACCESS.md](LAN-ACCESS.md) | Reaching the services from a Mac on the same network, without tunnels or a VPN |
| [REMOTE-ACCESS.md](REMOTE-ACCESS.md) | Reaching the services from outside your network: SSH tunnels and VPN |
| [CONTAINER-NETWORKING.md](CONTAINER-NETWORKING.md) | How containers reach each other within a stack, across stacks and across servers |
| [MULTI-SERVER.md](MULTI-SERVER.md) | Spreading the stacks across several servers on your LAN |

## Operations

| Guide | What it covers |
|---|---|
| [SERVER-SCAN.md](SERVER-SCAN.md) | What the server scan detects, the profile it saves and when it is out of date |
| [OBJECT-STORAGE.md](OBJECT-STORAGE.md) | The lab's Garage or your own S3-compatible provider, the `S3_*` settings and using them from notebooks |
| [BACKUP.md](BACKUP.md) | What a backup holds, every backup setting, the scheduled backup (days and times), an off-site copy over SSH, and rebuilding a lost server |
| [LOG-MANAGEMENT.md](LOG-MANAGEMENT.md) | Viewing container logs, and cleaning up and limiting the journal's disk use |

## Project

- [SERVER-TEST-CHECKLIST.md](SERVER-TEST-CHECKLIST.md): what still has to be tried on a real server.
- [CHANGELOG.md](../CHANGELOG.md): notable changes per version.
- [CONTRIBUTING.md](../CONTRIBUTING.md): how to work on the project.
- [SECURITY.md](../SECURITY.md): supported versions and how to report a security problem.
- [MAINTAINERS.md](MAINTAINERS.md): how the repository is protected, the settings behind it and the checklist for going public.
