# Monitoring agent

Small collectors that run on every server and report to [Monitoring](monitoring.md): node-exporter for host metrics, cAdvisor for per-container metrics, Alloy for the lab's container logs, and a GPU exporter on servers with an NVIDIA GPU and the container toolkit.

No container mounts the Docker or Podman socket. Podman container names come from the cgroup unit. Docker names come from a file the host writes.

The agent always runs on the server where you install it. It is never placed or migrated.

**Not verified on a real server**, including the log pipeline on Podman and rootless Docker. Run `./tests/probe-journal.sh` before relying on logs.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 2 (recommended) / 6-mlops |
| You learn | Collecting metrics and shipping logs |
| RAM | about 500 MB |
| Depends on | Monitoring |
| Cloud equivalent | CloudWatch agent |

## Install

Monitoring first. With several servers it must already be placed on one. Then **Install a stack → Monitoring agent**, or:

```bash
./scripts/install-monitoring-agent.sh
```

It writes `LOKI_URL`, `AILAB_SERVER_NAME` and a textfile folder into `.env`, finds the journal directory and starts the containers. With several servers, run `./scripts/install-monitoring.sh` again where Monitoring runs, so Prometheus lists the new one.

## Check it

```bash
./scripts/health.sh
```

`ailab-node-exporter`, `ailab-cadvisor` and `ailab-alloy` should be running. A healthy service has a green dot and a ✓ by `health`; one with a published port also has a ✓ by the port. `-` means there's nothing to check. In Grafana, Hosts and Containers should show this server. If logs have no container names:

```bash
./tests/probe-journal.sh
```

## Ports

No web page. Prometheus scrapes 9100 (node-exporter), 9180 (cAdvisor) and 9835 (GPU exporter). **They have no password.** On several servers, the server list opens them to the other servers' addresses only.

## How it fits

- Containers: `ailab-node-exporter`, `ailab-cadvisor`, `ailab-alloy`, and `ailab-gpu-exporter` with a GPU.
- Networks `ailab-agent` and `ailab-net`. Volume `ailab-alloy-data`.
- Images: node-exporter v1.13.1, cAdvisor v0.61.1, Alloy v1.22.0, GPU exporter 2.1.0.
- Alloy's pipeline is `configs/monitoring-agent/config.alloy`, copied from the repo on every install and update.

## Back up and remove

Nothing worth backing up. Remove it from the menu like any stack.

## When it breaks

| Problem | Fix |
|---|---|
| No systemd journal directory | Make the journal persistent, or accept no logs |
| User isn't in `systemd-journal` (Podman) | `sudo usermod -aG systemd-journal $USER`, log out and in, run the installer again |
| Logs without container names | Run `./tests/probe-journal.sh` and share the output |
| "Monitoring isn't placed on any server yet" | Run `./scripts/setup-servers.sh` |
| GPU dashboard empty | No GPU, or the toolkit isn't set up. The installer prints a hint |

## For production

Open metric ports with no password. Logs come only from the lab's own containers. The journal pipeline hasn't been tested on a real server. See [Known limits](../guides/production-limits.md).
