# Monitoring agent

**For:** learners (how metrics and logs are collected), engineers (what runs on each server and what it can see), production readers (see [Production notes](#production-notes)).

> **Not verified on a real server** on any runtime, including the log pipeline under Podman and rootless Docker. Run `./tests/probe-journal.sh` on a server before relying on logs. See [status](../guides/status.md).

| | |
|---|---|
| Tier | 2: recommended |
| Learning phase | 6-mlops |
| RAM (estimate) | about 500 MB (limits: node-exporter 128 MB, cAdvisor 384 MB, Alloy 384 MB, GPU exporter 128 MB) |
| Depends on | [Monitoring](monitoring.md) |
| Skills | metrics collection, log shipping |
| Cloud equivalent | CloudWatch agent |
| Verified on a real server | No |

## What it is

A set of small collectors that run on **every** server and report to [Monitoring](monitoring.md):
- **node-exporter**: host metrics (CPU, memory, disk, network).
- **cAdvisor**: per-container metrics. It reads the cgroups.
- **Alloy**: sends the lab's container logs from the systemd journal to Loki.
- **GPU exporter** (only with an NVIDIA GPU and the container toolkit): GPU metrics.

**No container mounts the Docker or Podman socket.** Podman names come from the cgroup unit. Docker names come from a file the host writes (`write_agent_container_names`) mapping IDs to names.

The agent is never placed or migrated to another server: it always runs on the server it is installed on.

## Install

Install Monitoring first. With several servers, it must be placed on one of them first.

Menu: **Install a stack → Monitoring agent**. Or:

```bash
./scripts/install-monitoring-agent.sh
```

The installer writes `LOKI_URL`, `AILAB_SERVER_NAME` and a text file folder path into `.env`, finds the journal directory, and starts the containers. With several servers, run `./scripts/install-monitoring.sh` again afterwards, where Monitoring runs, so Prometheus lists the new server.

## Check it works

```bash
./scripts/health.sh
```

Expect `ailab-node-exporter`, `ailab-cadvisor` and `ailab-alloy` running.

Then in Grafana (see [Monitoring](monitoring.md)):
- the **Hosts** and **Containers** dashboards show this server;
- logs in Loki carry container names. If they do not, run:

```bash
./tests/probe-journal.sh
```

## Reach it

The agent has no web page. Its ports are for Prometheus.

| Port | What |
|---|---|
| 9100 | node-exporter |
| 9180 | cAdvisor |
| 9835 | GPU exporter (only with a GPU) |

**These ports have no password.** On several servers, the server list opens them to the other servers' addresses only.

## How it connects

| | |
|---|---|
| Containers | `ailab-node-exporter`, `ailab-cadvisor`, `ailab-alloy`, `ailab-gpu-exporter` (GPU only) |
| Networks | `ailab-agent` (private) and `ailab-net` |
| Volume | `ailab-alloy-data` |
| `.env` keys | `LOKI_URL`, `AILAB_SERVER_NAME`, `AILAB_AGENT_TEXTFILE_DIR` (all written by the installer) |
| Images | node-exporter v1.13.1, cAdvisor v0.61.1, Alloy v1.22.0, GPU exporter 2.1.0 |

## Swap or extend

- **Add log sources:** the Alloy pipeline is `configs/monitoring-agent/config.alloy`. It is overwritten from the repo on install and update.
- **More exporters:** not set up. You can run your own and add them to `prometheus-agents.json`, but the installer rewrites that file.

## Backup and removal

Nothing to back up except Alloy's small position file. Remove it from the menu like any stack.

## Common failures

| Symptom | Cause | Fix |
|---|---|---|
| Warning: no systemd journal directory | The journal is not stored on disk | Make the journal persistent, or accept no logs |
| Warning: user isn't in the `systemd-journal` group (Podman) | Alloy cannot read the journal | `sudo usermod -aG systemd-journal $USER`, log out and in, run the installer again |
| Logs arrive without container names | Journal fields differ on this runtime | Run `./tests/probe-journal.sh` and share the output |
| "Monitoring isn't placed on any server yet" | Multi-server and no Monitoring placed | `./scripts/setup-servers.sh` |
| GPU dashboard empty | No GPU, or the toolkit is missing | The installer prints a hint when a GPU is present |

## Production notes

- Open metric ports without a password.
- Logs are limited to the lab's own containers. It is not a general log collector.
- Log shipping depends on the journal and the container name mapping, which has had no real-server test.
- See [Known limits for production](../guides/production-limits.md).
