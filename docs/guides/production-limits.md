# Known limits for production

For engineers considering the lab for real work.

**AI-LAB is a lab for learning and experimenting. It isn't production-ready.** The production path is the least tested part of the project, and this page lists what's missing or unconfirmed. If a gap isn't listed, don't assume it's covered.

## Not verified

Podman, rootless Docker, arm64, GPUs, multi-server, backup and restore, runtime switching, external S3 providers, and four stacks: Langfuse, Pipelines, Monitoring and Monitoring agent. See [status](status.md).

## Security

- **No TLS** (the encryption behind `https`). Everything speaks plain HTTP. The Caddy proxy stack was removed and nothing replaced it. Put your own TLS in front.
- **Rootful Docker bypasses UFW.** Its published ports skip UFW rules. Podman and rootless Docker don't. Use the publish address or your provider's firewall.
- **Few logins.** The Dashboard and Garage's S3 endpoint have no user accounts. JupyterLab has one token, LiteLLM one master key, PostgreSQL one admin login. No SSO, no per-user access.
- **Secrets in one file.** Every container that reads `.env`, notebooks included, can see every secret. There's no secret manager.
- **Open by default on a LAN.** Ports answer on every interface unless the server looks internet-facing. Check **Network access**.
- **Cloud firewalls** are yours to set. The lab doesn't touch them.

## Data and availability

- Everything is single node. PostgreSQL has no replication (a second live copy) or failover (something taking over when it stops). Garage runs with replication factor 1 and a fixed 100 GB layout.
- Backups are volume copies plus a SQL dump, with an optional rsync copy over SSH. No point-in-time recovery, and restore is untested. An external S3 provider's data isn't included.
- The lab never changes PostgreSQL's major version. Upgrading is a manual dump and restore.
- The default model is small. On a CPU it's slow.

## Operations

- No update notifications (see `TODO.md`).
- Prometheus and Loki have no password, and there's no alerting.
- RAM figures are estimates. Containers have limits, but nothing alerts you at the host level.
- Update overwrites some deployed config files from the repo, such as LiteLLM's model list, so local edits don't last.
- Only one runtime runs at a time. Switching hasn't been tested on a real server.
- Removing a stack never drops its databases in PostgreSQL.

## By stack

| Stack | Limit |
|---|---|
| PostgreSQL | Default settings, no tuning, replication, pooling or TLS |
| Object storage | One node, one shared key |
| LLM gateway | One master key, no TLS, small CPU model |
| JupyterLab | Code execution behind one token, holds the gateway and S3 keys |
| Dashboard | No login, state only as fresh as the last refresh |
| Langfuse | About 6 GB of RAM, prompts stored in clear |
| Pipelines | LocalExecutor only, one scheduler, DAGs in a volume rather than git |
| Monitoring | 15 days of metrics, 7 of logs, no auth, no alerts |
| Monitoring agent | Open metric ports, logs only from lab containers |

## Several servers

Multi-server mode exists in code and is described in [Multi-server](../MULTI-SERVER.md). It has never run on two real servers. There's no primary server and no failover.

## Before you rely on it

1. Run the relevant part of [SERVER-TEST-CHECKLIST.md](../SERVER-TEST-CHECKLIST.md) on your own server and report what you find.
2. Test a restore before you need one.
3. Put your own TLS, authentication and firewall in front of anything reachable beyond a private network.
