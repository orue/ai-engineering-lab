# Known limits for production

**For:** engineers deploying the lab on in-house or cloud servers for real work.

**AI-LAB is a learning and experimenting lab. It is not production-ready.** The production path is the least tested part of the project. This page collects what is missing or unconfirmed. Where a gap is not listed here, do not assume it is covered.

Each stack guide has a short "Production notes" section that points here.

## Not verified on a real server

See [status](status.md) for the full table. In short: Podman, rootless Docker, arm64, NVIDIA GPU, multi-server, backup and restore, switching runtimes, external S3 providers, and the stacks Langfuse, Pipelines, Monitoring and Monitoring agent.

## Security

| Gap | Detail |
|---|---|
| No TLS | Every service speaks plain HTTP. The Caddy proxy stack was removed and nothing replaced it. Put your own TLS in front |
| Rootful Docker bypasses UFW | Rootful Docker's published ports do not go through UFW rules (Podman and rootless Docker do). Use the publish address (below) or the cloud firewall instead |
| Few logins | The Dashboard and Garage's S3 endpoint have no user accounts. JupyterLab has one token, LiteLLM one master key, PostgreSQL one admin login. There is no SSO or per-user access |
| Secrets in one file | Passwords and keys sit in `~/.config/containers/systemd/.env`. Every container that reads it, including notebooks, can see them. No secret manager |
| Open by default on a LAN | On a server not detected as internet-facing, ports are published on every interface. Check with the menu's **Network access** |
| Cloud firewalls | Your provider's firewall is separate from UFW. The lab does not configure it |

## Data and availability

| Gap | Detail |
|---|---|
| Single node everywhere | PostgreSQL has no replication or failover. Garage runs with replication factor 1 and a fixed 100 GB layout |
| Backups | Volume copies plus a SQL dump, with an optional rsync copy over SSH. No point-in-time recovery. Restore is unverified. Backups of an external S3 provider are not included |
| PostgreSQL upgrades | The lab never changes the major version. Upgrading is a manual dump and restore |
| Model quality | The default model is a small 4B model. LLM answers are slow on a CPU |

## Operations

| Gap | Detail |
|---|---|
| Updates | Pinned versions are re-pulled on request. There are no update notifications (see `TODO.md`) |
| Monitoring | The Monitoring stack is not verified, and Prometheus and Loki have no password |
| Memory | RAM figures are estimates, not measurements. Limits are set per container, but nothing alerts you at the host level |
| Config edits | Some deployed config files are overwritten from the repo on every install and update (for example LiteLLM's model list), so local edits do not last |
| One runtime at a time | Only the active runtime runs. Switching moves stacks and data and has not been tested on a real server |

## By stack

| Stack | Limit |
|---|---|
| PostgreSQL | Default settings, no tuning, no replication, no TLS, no pooling |
| Object storage | Single node, replication factor 1, fixed 100 GB layout, one shared key |
| LLM gateway | One master key, no TLS, a small CPU model, config file overwritten on update |
| JupyterLab | Remote code execution behind one token; holds the gateway and S3 keys |
| Dashboard | No login; state is only as fresh as the last refresh |
| Langfuse | Needs about 6 GB; prompts and answers are stored in clear; databases are not dropped on removal |
| Pipelines | LocalExecutor only (tasks run in the scheduler), one scheduler, DAGs live in a volume, not in git |
| Monitoring | No alerting or Alertmanager, no auth on Prometheus and Loki, 15 days of metrics, 7 days of logs |
| Monitoring agent | Open metric ports, logs only from the lab's own containers, journal pipeline untested |

## Multi-server

Multi-server mode (a shared server registry, placement proposals, cross-server firewall rules and migration) exists in code and is documented in [Multi-server](../MULTI-SERVER.md). It has not been run on two real servers. There is no primary server and no automatic failover.

## Before you rely on it

1. Run the relevant section of [SERVER-TEST-CHECKLIST.md](../SERVER-TEST-CHECKLIST.md) on your own server and runtime, and report the results.
2. Test a restore from a backup before you need one.
3. Put your own TLS, authentication and firewall in front of anything reachable beyond a private network.
