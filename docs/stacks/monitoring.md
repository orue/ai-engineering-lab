# Monitoring

Prometheus stores metrics (numbers over time, like CPU use) for 15 days. Loki stores container logs for 7 days. Grafana is the web page, with four dashboards in a folder called AI-LAB: Hosts, Containers, GPU and Lab stacks.

The data comes from the [monitoring agent](monitoring-agent.md). Without it, the dashboards are empty.

**Not verified on a real server.**

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 2 (recommended) / 6-mlops |
| You learn | Metrics, logs and dashboards. No alerts are set up |
| RAM | about 2 GB |
| Depends on | nothing, but you need the agent for data |
| Cloud equivalent | CloudWatch |

## Install

**Install a stack → Monitoring**, then install the agent on this server and every other one. Or:

```bash
./scripts/install-monitoring.sh
```

It generates the Grafana admin password in `.env` and sets up the dashboards and data sources. When you add a server later, run this installer again so Prometheus lists it.

## Check it

```bash
./scripts/health.sh
```

`ailab-prometheus`, `ailab-loki` and `ailab-grafana` should be running. A healthy service has a green dot and a ✓ by `health`; one with a published port also has a ✓ by the port. `-` means there's nothing to check. Open Grafana, sign in as `admin`, and look at AI-LAB → Hosts. With the agent installed you should see this server. In Prometheus, **Status → Targets** should show the `node` and `cadvisor` targets up.

## Connect

| | Address | Login |
|---|---|---|
| Grafana | `http://<server>:3000` | `admin`, `GF_SECURITY_ADMIN_PASSWORD` |
| Prometheus | `http://<server>:9090` | none |
| Loki | `http://<server>:3100` | none |

Prometheus and Loki have no password. Keep their ports on a private network.

## How it fits

- Networks: private `ailab-monitoring` and `ailab-net`. Volumes `ailab-prometheus-data`, `ailab-loki-data`, `ailab-grafana-data`.
- Images: Prometheus v3.16.0, Loki 3.7.11, Grafana 13.3.2.
- Prometheus reads its list of agents from `prometheus-agents.json`, which the installer writes from the server list. With one server that's the local agent.
- If an agent is on a GPU server other than this one, add the server's name to `MONITORING_GPU_SERVERS` in `.env` and run the installer again.
- Agents push logs to Loki on port 3100.

## Change it

Dashboards you edit in Grafana can be overwritten by the provisioned ones on the next install or update, so export a copy first. Retention is a flag in the Prometheus definition (15d) and a setting in `configs/monitoring/loki.yaml` (7 days).

There are no alerts. The rules file only renames container series, and there's no Alertmanager.

## Back up and remove

Metrics and logs are rarely worth backing up. The Grafana volume holds changes you made in the page. **Remove a stack → Keep data** leaves all three volumes; **Delete everything** removes them.

## When it breaks

| Problem | Fix |
|---|---|
| Dashboards are empty | No agent, or it can't reach Prometheus. Check **Status → Targets** |
| A new server is missing | Run `./scripts/install-monitoring.sh` again |
| GPU dashboard empty | Expected without an NVIDIA GPU. See the [agent guide](monitoring-agent.md) |

## For production

No login on Prometheus and Loki, no TLS (the encryption behind `https`), no alerting, short retention, and one copy of the data on one disk. See [Known limits](../guides/production-limits.md).
