# Monitoring

**For:** learners (metrics, logs and dashboards), engineers (see CPU, memory, containers and logs for the whole lab), production readers (see [Production notes](#production-notes)).

> **Not verified on a real server** on any runtime. This page follows the installer and the definitions, not a real run. See [status](../guides/status.md).

| | |
|---|---|
| Tier | 2: recommended |
| Learning phase | 6-mlops |
| RAM (estimate) | about 2 GB (limits: Prometheus 1 GB, Loki 1 GB, Grafana 512 MB) |
| Depends on | nothing itself. Install the [monitoring agent](monitoring-agent.md) to get data |
| Skills | metrics, dashboards, logs, alerting |
| Cloud equivalent | CloudWatch |
| Verified on a real server | No |

## What it is

Three containers that store and show monitoring data:
- **Prometheus** stores **metrics**: numbers over time such as CPU use. It keeps 15 days.
- **Loki** stores **logs** from containers. It keeps 7 days.
- **Grafana** is the web page. It comes with four dashboards in a folder called AI-LAB: **Hosts**, **Containers**, **GPU** and **Lab stacks**.

The data is collected by the [monitoring agent](monitoring-agent.md). Monitoring alone shows empty dashboards.

## Install

Menu: **Install a stack → Monitoring**. Then install the **Monitoring agent**, on this server and on every other one. Or:

```bash
./scripts/install-monitoring.sh
```

The installer generates the Grafana admin password in `.env`, provisions the dashboards and the Prometheus and Loki data sources, and starts the three containers. When you add a server later, run this installer again so Prometheus lists it.

## Check it works

```bash
./scripts/health.sh
```

Expect `ailab-prometheus`, `ailab-loki` and `ailab-grafana` running.

1. Open Grafana, sign in as `admin`.
2. Open the AI-LAB folder, then **Hosts**.
3. Expect charts for this server once the agent is installed. The checklist item for this stack is that all four dashboards show data.

In Prometheus (`:9090`), **Status → Targets** should list `node` and `cadvisor` targets as up.

## Reach it

| What | Address | Credentials |
|---|---|---|
| Grafana | `http://<server>:3000` | user `admin`, password `GF_SECURITY_ADMIN_PASSWORD` in `.env` |
| Prometheus | `http://<server>:9090` | **none** |
| Loki | `http://<server>:3100` | **none** |

Prometheus and Loki have no password. Keep their ports on a private network.

## How it connects

| | |
|---|---|
| Containers | `ailab-prometheus`, `ailab-loki`, `ailab-grafana` |
| Ports | 9090, 3100, 3000 |
| Networks | `ailab-monitoring` (private) and `ailab-net` |
| Volumes | `ailab-prometheus-data`, `ailab-loki-data`, `ailab-grafana-data` |
| `.env` keys | `GF_SECURITY_ADMIN_PASSWORD`, `MONITORING_GPU_SERVERS` (optional) |
| Images | Prometheus v3.16.0, Loki 3.7.11, Grafana 13.3.2 |

- **Scraping:** Prometheus reads a list of agents (`prometheus-agents.json`) that the installer writes from the server list. On one server that is the local agent. On several servers it is every server with an address in the registry.
- **GPU on another server:** list the server's name in `MONITORING_GPU_SERVERS` in `.env`, then run the installer again.
- **Logs:** agents push to Loki on port 3100.
- Container metrics are renamed to the lab's `ailab-…` names with a recording rule, on both runtimes.

## Swap or extend

- **Edit or add a dashboard** in Grafana. Changes made in the web page can be overwritten by the provisioned dashboards on the next install or update. Export a copy first.
- **Change retention:** the 15 days is a flag in the Prometheus definition and the 7 days is in `configs/monitoring/loki.yaml`.
- **Alerts:** none. The rules file only has recording rules (it renames container series), and no Alertmanager is installed. "Alerting" in the catalog's skills is not implemented yet.

## Backup and removal

- **Back up:** the three volumes. Metrics and logs are usually not worth backing up. The Grafana volume holds changes you made in the web page. *Unverified.*
- **Remove, keep data / delete everything:** works as for the other stacks. Deleting loses history.

## Common failures

| Symptom | Cause | Fix |
|---|---|---|
| Dashboards are empty | No agent installed, or it cannot reach Prometheus | Install the monitoring agent; check Targets in Prometheus |
| A new server is missing | Prometheus does not list it yet | Run `./scripts/install-monitoring.sh` again |
| GPU dashboard is empty | No GPU, or the exporter is not running | Expected without an NVIDIA GPU. Otherwise see the [agent guide](monitoring-agent.md) |
| Grafana is slow to start | First start provisions data | Wait a minute |

## Production notes

- No authentication on Prometheus and Loki, and no TLS anywhere.
- No alerting and no notification channel.
- Short retention, and a single copy of the data on one disk.
- Only one Monitoring per lab. Several servers send to it, but it is a single point.
- See [Known limits for production](../guides/production-limits.md).
