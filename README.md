# AI-LAB

Container infrastructure for a home server using **Podman Quadlets** (default) or **Docker Compose** on Ubuntu 24.04 LTS or newer. With Podman, all services run rootless under systemd; Docker can run rootful or rootless. Both can be installed side by side; one is the active runtime the stacks run on, and you can switch between them later. See [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md).

## Contents

- [What it looks like](#what-it-looks-like)
- [Container Stacks](#container-stacks)
- [Requirements](#requirements)
- [Quick Start](#quick-start)
- [Menu Reference](#menu-reference)
- [Container Runtime](#container-runtime)
- [Managing Services](#managing-services)
- [Updating](#updating)
- [Backup and Restore](#backup-and-restore)
- [Firewall](#firewall)
- [Networking](#networking)
- [How It Works](#how-it-works)
- [Troubleshooting](#troubleshooting)
- [Uninstalling](#uninstalling)
- [Security Notes](#security-notes)
- [Contributing](#contributing)
- [Project Structure](#project-structure)
- [License](#license)

All the guides in `docs/` are listed in [docs/README.md](docs/README.md).

## What it looks like

`./ai-engineering-lab.sh` on a fresh server, before anything is installed (plain menus; with [gum](https://github.com/charmbracelet/gum) the same options are an arrow-key list):

```text
╭─ ◆ AI-LAB ──────────────────────────────────────────────── v0.3.0 · 9ec7b48 ─╮
│ ┌─┐ ┬    ┬  ┌─┐┌┐   Host     srv1 · 192.168.1.10 · Ubuntu 24.04.1 LTS        │
│ ├─┤ │ ── │  ├─┤├┴┐           cpu ▰▱▱▱▱ 0%  mem ▰▱▱▱▱ 6%  disk ▰▱▱▱▱ 1%       │
│ ┴ ┴ ┴    ┴─┘┴ ┴└─┘  Runtime                                                  │
╰─────────────────────────────────────────────────── single server · up 4d 0h ─╯

  Checks

  Services

  What would you like to do?

  Stacks
    1) Install a stack
    2) Install all stacks for this server
    3) Remove a stack

  Services
    4) Health check
    5) Service URLs
    6) View service logs
    7) Restart a service
    8) Resource usage

  Maintenance
    9) Update containers
   10) Upgrade images to the latest versions
   11) Back up volumes
   12) Edit settings (.env)

  System
   13) Scan this server
   14) Set up multi-server mode
   15) Migrate a stack to another server
   16) Network access
   17) Firewall (UFW)
   18) Update Ubuntu packages

  Container runtime
   19) Set up runtime

  Danger zone
   20) ! Restore volumes from backup (destructive)
   21) ! Uninstall / Reset (destructive)
   22) ! Upgrade Ubuntu release (destructive)

  Help
   23) Help
   24) About / version

    h) Help    q) Quit

  Choose [1-24, h, q]:
```

Once a runtime is set up and stacks are installed, **Runtime**, **Checks** and **Services** fill in (see [Menu Reference](#menu-reference)).

## Container Stacks

Every stack runs on either runtime, with the same container, volume and network names, all prefixed `ailab-`. The catalog has 20 stacks in three tiers. Nine can be installed today; the other 11 are **planned**: they are listed as *coming soon* and can't be selected.

| Tier | Available | Planned |
|---|---|---|
| **1: minimum** | PostgreSQL, Object storage, LLM gateway, JupyterLab, Dashboard | |
| **2: recommended** | Langfuse, Pipelines (Airflow + dbt), Monitoring, Monitoring agent | |
| **Optional** | | Lakehouse, Streaming, vLLM, Qdrant, MLflow, Metabase, Forgejo, n8n, Open WebUI, MongoDB, ZenML |

Tier 1 needs no GPU and no API keys. By the catalog's estimates it uses about 12 GB of RAM, so plan on a 16 GB server; an 8 GB one gets **Tier 1 lite** (a smaller model, no JupyterLab), and a 4 GB one only the data stacks and the dashboard.

| Stack | Containers | Ports | What it is | Cloud equivalent |
|---|---|---|---|---|
| **PostgreSQL** | ailab-postgres, ailab-cloudbeaver | 5432, 8978 | PostgreSQL 17 with pgvector and `pg_stat_statements`, plus the CloudBeaver web client | RDS / Cloud SQL |
| **Object storage** | ailab-garage | 3900 (S3), 3903 (admin, `127.0.0.1` only) | Single-node Garage with the buckets `lakehouse`, `mlflow` and `langfuse`, or [your own S3 provider](docs/OBJECT-STORAGE.md) | S3 / GCS |
| **LLM gateway** | ailab-ollama, ailab-litellm | 4000 | Ollama runs the models (CPU, or an NVIDIA GPU when the container toolkit is set up); LiteLLM is the one OpenAI-compatible API apps call. Ollama isn't published | Bedrock / Azure OpenAI |
| **JupyterLab** | ailab-jupyter | 8888 | DuckDB, dlt, Polars, LangGraph, Pydantic AI, MCP, Ragas, psycopg and an OpenAI client already pointed at LiteLLM, in an image built on the server from a locked package list | SageMaker Studio |
| **Langfuse** | ailab-langfuse-web, ailab-langfuse-worker, ailab-clickhouse, ailab-valkey | 3001 | Langfuse 4: traces, costs and evaluations of every LLM call. Data goes to PostgreSQL (a `langfuse` database), ClickHouse, Valkey and the `langfuse` bucket of object storage. Installing it creates the `ai-lab` project with keys in `.env` and points LiteLLM at it. Admin login `admin@ailab.local`, password `LANGFUSE_ADMIN_PASSWORD` in `.env`; on a LAN set `LANGFUSE_URL` | LangSmith |
| **Pipelines** | ailab-airflow-api, ailab-airflow-scheduler, ailab-airflow-dag-processor, ailab-airflow-triggerer | 8085 | Airflow 3 (LocalExecutor) in an image built on the server with dbt Core (PostgreSQL adapter), dlt and Cosmos from a locked package list. Metadata is in PostgreSQL (an `airflow` database); pipelines write to a `lab` database with pgvector. Admin password: `AIRFLOW_ADMIN_PASSWORD` in `.env`. [Starter project](examples/starter-pipeline/) and [MCP server](examples/mcp-lab-server/) | MWAA / Cloud Composer |
| **Dashboard** | ailab-dashboard | 8090 | The catalog by tier and phase: what is installed, RAM budget, what to install next | Cloud console |
| **Monitoring** | ailab-prometheus, ailab-loki, ailab-grafana | 9090, 3100, 3000 | Prometheus (15 days of metrics), Loki (7 days of logs) and Grafana with four provisioned dashboards: Hosts, Containers, GPU, Lab stacks. Grafana's admin password is `GF_SECURITY_ADMIN_PASSWORD` in `.env`. Prometheus and Loki have no password: keep them on a private network | CloudWatch |
| **Monitoring agent** | ailab-node-exporter, ailab-cadvisor, ailab-alloy (+ ailab-gpu-exporter with an NVIDIA GPU) | 9100, 9180, 9835 | Runs on **every** server, never placed or migrated: host and container metrics (cAdvisor reads the cgroups; no container mounts the Docker or Podman socket) and the lab's container logs from the journal to Loki | CloudWatch agent |

Each stack has a guide in [docs/stacks/](docs/stacks/), and [docs/guides/getting-started.md](docs/guides/getting-started.md) walks through a first install. What has been tested on a real server is in [docs/guides/status.md](docs/guides/status.md).

Each stack belongs to one learning phase: `1-sql`, `2-pipelines`, `3-lakehouse`, `4-streaming`, `5-ai`, `6-mlops`. The catalog (status, tier, phase, RAM, dependencies, skills, cloud equivalent, docs link) lives in `scripts/lib-ai-engineering-lab.sh`; `./scripts/catalog.sh` prints it as JSON.

**Tier 1 quick start:** run `./ai-engineering-lab.sh`, set up a runtime, then choose **Install all stacks for this server** and press Enter on the pre-selected Tier 1. Stacks install in dependency order. When it's done:

- Dashboard: `http://<server>:8090`
- JupyterLab: `http://<server>:8888` (token: `JUPYTER_TOKEN` in `.env`), then open `work/quickstart.ipynb`
- LiteLLM: `http://<server>:4000/v1`, model `default` (key: `LITELLM_MASTER_KEY` in `.env`); the one model pulled on first install is `OLLAMA_DEFAULT_MODEL` in `.env` (when unset, the installer picks `qwen3:4b-instruct-2507-q4_K_M`, `qwen3:1.7b` on a Tier 1 lite server, or `qwen3.5:4b-q4_K_M` with an NVIDIA GPU of 8 GB or more)
- CloudBeaver: `http://<server>:8978` (login: `CB_ADMIN_NAME` / `CB_ADMIN_PASSWORD` in `.env`); the database is already registered, you enter its password once
- Garage S3: `http://<server>:3900`, region `garage`, path-style addressing (settings: the `S3_*` variables in `.env`). To use your own S3-compatible provider instead, see [docs/OBJECT-STORAGE.md](docs/OBJECT-STORAGE.md)

Secrets for Garage, LiteLLM and Jupyter are generated into `.env` the first time and kept after that. The first JupyterLab install builds its image, which downloads several gigabytes.

**Coming from an install made before the `ailab-` names?** The installers stop while the old deployment is there. Run `./scripts/reset.sh --leftovers`: it offers a backup of the old volumes, removes the old services, containers and files, and asks about each volume. **Data is not copied into the new volumes**; load what you want to keep yourself (for PostgreSQL, from a `pg_dumpall` dump).

## Requirements

- **OS:** Ubuntu Server 24.04 LTS or newer (the scripts use `apt`, systemd and bash 5; other distros and macOS are not supported)
- **Container runtime:** Podman 4.9+ (default) or Docker Engine with the compose plugin. The setup scripts below install either one.
- **systemd user lingering** for rootless Podman/Docker, so services start at boot (the setup scripts turn it on)
- **Memory:** about 3 GB at the very least; see [what each size gets](#supported-environments)
- **Access:** a user account with `sudo` (for installing packages and the firewall), and `git`
- **Optional:** [gum](https://github.com/charmbracelet/gum) for arrow-key menus and spinners. `./ai-engineering-lab.sh` installs it the first time it starts without it (Charm's apt repository, needs sudo) and restarts the menu to use it; if that fails or you cancel, the plain menus are used and it isn't tried again. Install it later with `./scripts/install-gum.sh`. Everything works without it.

### Supported environments

A home server, a single cloud VPS or several servers, on x86_64 or arm64, with or without an NVIDIA GPU. What matters is Ubuntu 24.04 or newer with systemd. All Tier 1 images are published for both architectures.

**Memory.** The smallest machine each form of Tier 1 is recommended on, worked out from the catalog's RAM estimates (which are estimates, not measurements) with room left for the operating system and peaks:

| What you get | Machine RAM from |
|---|---|
| Full Tier 1 | 15 GB |
| Tier 1 lite | 6 GB |
| Data stacks and dashboard | 3 GB |

So a "16 GB" server gets the full Tier 1, an "8 GB" one lite, and a "4 GB" one no model.

**Scan and recommendations.** **Scan this server** reads the machine without root ([docs/SERVER-SCAN.md](docs/SERVER-SCAN.md)), and the install menus then group stacks as **Recommended for this server** (pre-selected), **Also fits**, **Not recommended** (asks first) and **Not supported here**.

**Security defaults.** A server that may face the internet publishes ports on `127.0.0.1` only until you choose otherwise; see [Security Notes](#security-notes).

**Cloud providers.** The scan recognizes AWS, Google Cloud, Azure, DigitalOcean, Hetzner, Akamai/Linode and Hostinger from the machine's own hardware strings, without network calls. Some, often Linode and Hostinger, look like a plain virtual machine and are reported as unknown, which changes nothing: every virtual machine counts as possibly exposed. On any provider, its own firewall (security groups and the like) is separate from UFW, and many instances show only a private address while being reachable through NAT.


## Quick Start

On the server, as your normal (non-root) user:

```bash
git clone https://github.com/orue/ai-engineering-lab.git
cd ai-engineering-lab
./ai-engineering-lab.sh
```

`ai-engineering-lab.sh` is the main entry point. It opens the menu straight away, even on a fresh server with nothing installed; the header shows what's missing. From there:

1. Choose **Edit settings (.env)**. It creates `~/.config/containers/systemd/.env` from `.env.example` and opens it in your editor. Replace every `changeme_*` password before you install anything.
2. Choose **Container runtime → Set up runtime** (or go straight to **Install a stack**, which asks first). Pick the runtime to start with, Podman or Docker. An installed runtime is offered as the default; if both are installed, you pick one and the other stays installed but unused. The choice is saved as the active runtime (`RUNTIME=` in `.ai-engineering-lab.conf`). Later you can install the other runtime and switch, and the stacks and their data move with you (see [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md#switching-the-active-runtime)). You can also run `./scripts/setup-podman.sh` or `./scripts/setup-docker.sh` directly.
3. Choose **Service URLs** to see where each service is.

Running several servers? Choose **Set up multi-server mode** first (or run `./ai-engineering-lab.sh --setup`). Without it the menu assumes a single server.

You can run `ai-engineering-lab.sh` from any directory, or link it onto your `PATH`:

```bash
ln -s "$PWD/ai-engineering-lab.sh" ~/.local/bin/ai-engineering-lab
```

Other options:

```bash
./ai-engineering-lab.sh --setup     # re-run the server setup wizard
./ai-engineering-lab.sh --help      # usage
./ai-engineering-lab.sh --version   # version
```

> **Settings live outside the repo.** Containers read only `~/.config/containers/systemd/.env`. The `.env.example` in the project root is a template, and editing it has no effect. When a `git pull` adds new variables to the template, copy them into your `.env`.

> **Upgrading from an older checkout?** The menu used to be `./scripts/install.sh`. That path still works but prints a deprecation notice and will be removed in a future release.

## Menu Reference

The header is pinned to the top of the terminal: the AI-LAB banner, **Host** and **Runtime** stay visible on every screen, including while menus, prompts and long command output scroll below them. On a terminal 80 columns or wider it is the banner in a rounded frame; narrower terminals, or a locale without UTF-8, get a compact one-line `AI-LAB` label instead. Either way it is 6 lines. The values are read live each time you return to the main menu.

```
╭─ ◆ AI-LAB ──────────────────────────────────────────────── v0.3.0 · 9ec7b48 ─╮
│ ┌─┐ ┬    ┬  ┌─┐┌┐   Host     srv1 · 192.168.1.10 · Ubuntu 24.04.1 LTS        │
│ ├─┤ │ ── │  ├─┤├┴┐           cpu ▰▱▱▱▱ 3%  mem ▰▱▱▱▱ 8%  disk ▰▰▱▱▱ 24%      │
│ ┴ ┴ ┴    ┴─┘┴ ┴└─┘  Runtime  ● Podman 4.9.3 (in use) · Docker 29.1.2         │
╰────────────────────────────────────────────────── single server · up 12d 4h ─╯
```

- **Top border**: the project version and git commit.
- **Host**: hostname, IP and OS, then CPU load, RAM and disk use as bars (green, yellow over 70%, red over 90%). The kernel is under **About / version**.
- **Runtime**: both runtimes. The active one comes first, marked `(in use)`, with a dot: green when it's reachable, yellow when it's installed but not responding, red when it's missing (the fix is under **Checks**). The other one follows, dimmed, with its version or `not installed`. Docker's mode (rootful/rootless) is shown when it fits. Empty before setup.
- **Bottom border**: the server mode (dimmed until servers are configured; "multi-server · *this server*" in multi-server mode) and uptime.

Below the pinned header, and scrolling with the rest of the screen:

- In multi-server mode, the configured servers and their stacks.
- **Checks**: the active runtime ready, lingering, `.env`, gum, an unfinished runtime switch or removal, with a hint under anything that needs fixing. Empty when nothing is installed or configured.
- **Services**: a summary, a legend and every service installed on the active runtime with its state, read from `systemctl --user` (Podman) or `docker ps` (Docker). Empty when no stacks are installed. When states can't be read (Docker daemon stopped, no systemd user session) it says **unknown** and why.

With gum, use the arrow keys and Enter, and Esc to go back (Esc on the main menu quits). Without gum, type the option number. `b` goes back, `q` quits from any screen, and `h` shows help. Options marked **(destructive)** ask for confirmation first and can delete data.

| Group | Option | What it does |
|---|---|---|
| Stacks | Install a stack | Install or reinstall one stack. Stacks are listed as **Recommended for this server**, **Also fits**, **Not recommended** (asks before installing, and says why) and **Not supported here** (can't be picked), from the [server scan](docs/SERVER-SCAN.md); it offers to scan first, and lists them plainly if you decline. Before setup it first asks for the runtime (as **Set up runtime**); afterwards it uses the recorded one and stops if it's missing. |
| | Install all stacks for this server | A multi-select of the stacks assigned to this server, grouped as in **Install a stack**, with the [recommended](docs/SERVER-SCAN.md#recommendations) ones pre-selected. It adds what the selection needs, shows the total against this server's RAM budget, asks before installing anything not recommended and installs in dependency order. Without a scan, Tier 1 is pre-selected. Starts with the same runtime step. On a server with no stacks the header suggests it. |
| | Remove a stack | Remove one stack. Choose **Keep data** (volumes and images stay, so a reinstall picks the data back up) or **Delete everything** (also deletes its volumes and images). |
| Services | Health check | Table of each service's state, health check and port (`scripts/health.sh`). |
| | Service URLs | Web and network addresses of the installed services. |
| | View service logs | Last 50 log lines of a service, then optionally follow them live. |
| | Restart a service | Restart one service or all of them, for example after editing `.env`. |
| | Resource usage | Disk, memory, image and per-stack volume usage. |
| Maintenance | Update containers | Re-pull the pinned image versions and restart what changed (`scripts/update.sh`). |
| | Upgrade images to the latest versions | Look up the newest image versions, record them for this server in `~/.config/ai-engineering-lab/image-pins` (outside the repo, so `git pull` never conflicts), update the deployed stacks and restart. PostgreSQL's version isn't changed (`scripts/upgrade.sh`). |
| | Back up now | Save stack volumes as `.tar.gz` archives, a PostgreSQL SQL dump and your settings (`.env`, server list), and remove the oldest backups beyond the limit (`scripts/backup.sh`). |
| | Backup settings & schedule | Set where backups go, how many to keep, which stacks and extras they include, the days and times of the automatic backup, and an off-site copy on another machine over SSH. Shows the last result (`scripts/backup-schedule.sh`, `docs/BACKUP.md`). |
| | Edit settings (.env) | Open your `.env` in `$VISUAL`/`$EDITOR` (or nano/vim/vi). Creates it from the template if it doesn't exist. |
| System | Scan this server | Show this machine's CPU, memory, disk, GPU, OS, provider, network and installed stacks, and save them as its server profile. Needs no root. The header says when there is no scan or it is out of date (`scripts/scan-server.sh`, [docs/SERVER-SCAN.md](docs/SERVER-SCAN.md)). |
| | Set up multi-server mode | Single- or multi-server mode and which stacks run on which server, with a placement proposed from a scan of each server (`scripts/setup-servers.sh`). |
| | Migrate a stack to another server | Move a stack and its data to another server over SSH (`scripts/migrate.sh`). |
| | Add, remove or check servers | Multi-server only: list the servers, ask each for its runtime, stacks and copy of the server list, or add and remove servers (`scripts/servers.sh`). |
| | Sync server list | Multi-server only: copy this server's server registry to the other servers, e.g. after one couldn't be reached (`scripts/sync-servers.sh`). |
| | Network access | Choose where the stacks' ports answer: this server only, a private or Tailscale address, or every interface. Applying it installs the stacks again, which restarts them (`scripts/network-access.sh`). See [Security Notes](#security-notes). |
| | Firewall (UFW) | Open or close the stack ports in UFW (`scripts/ufw-setup.sh`). |
| | Update Ubuntu packages | `apt update` + `apt upgrade` for the current release (security and bug fixes). Works with nothing installed; held packages, such as a pinned Docker version, stay held. |
| Container runtime | Runtime status | Shown once a runtime is installed. Podman and Docker side by side (installed, active, running, enabled at boot, containers, volumes, quadlet files), then checks: both running containers, the inactive one running or starting at boot, Podman's `podman-docker` shim, a `DOCKER_HOST` the lab didn't set. Changes nothing (`scripts/runtime-status.sh`). |
| | Set up runtime | Only before setup. Pick the runtime the stacks start on: Podman (Ubuntu's apt) or Docker (Docker's apt repo, rootful or rootless), and set it up (lingering, rootless setup, socket). An installed runtime is offered as the default and set up, not reinstalled. |
| | Install Podman / Install Docker | After setup, for whichever runtime isn't installed. Installs it alongside the active one, which stays active (`scripts/setup-podman.sh`, `scripts/setup-docker.sh`). |
| | Switch active runtime | Shown while both runtimes are installed. Lists the installed stacks and what will happen to them, then (after you type `SWITCH`): stops them on the current runtime, keeping its containers and volumes; makes the other runtime active; installs the same stacks there; copies each volume's data across (or starts fresh, if you choose); and checks every service. Then it stops the old runtime and disables it at boot (it stays installed) and recommends a reboot to clear its firewall rules. Rolls back to the previous runtime if anything fails or you press Ctrl+C. Logs every step (`scripts/switch-runtime.sh`, `--dry-run` to preview). See [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md#switching-the-active-runtime). |
| | Roll back unfinished switch | Shown only when a switch was interrupted (e.g. by a reboot). Stops what was started on the new runtime and brings the stacks back on the previous one (`scripts/switch-runtime.sh --rollback`). |
| | Make the other runtime active | Shown when the active runtime isn't installed but the other one is. Records the other one as active and offers to start stacks an earlier switch left stopped there (`scripts/switch-runtime.sh --activate <rt>`). |
| | Check / repair runtime | After setup. Check the active runtime and re-run its setup script. |
| | Update runtime packages | After setup. Update an installed runtime (it asks which when both are installed), or pin a Docker version (`scripts/update-runtime.sh`). |
| | Remove runtime | Completely uninstalls Podman or Docker (it asks which when both are installed): containers, images, volumes, networks, packages, data and config folders, apt source, network interfaces, firewall chains, units, and the system changes the project made. It shows what will go, then asks you to type the runtime's name (`podman` or `docker`). **Deletes all of the runtime's containers and data, including any created outside this project.** The active runtime is blocked while stacks are installed on it (switch them or use **Uninstall / Reset**). Removing the inactive one also deletes the stacks a switch left stopped there. Logs every step and verifies nothing is left. After the active runtime is removed, the menu offers to make the other installed runtime active; otherwise it goes back to **Set up runtime**. If it fails partway, running it again finishes the job (`scripts/uninstall-runtime.sh`). |
| Danger zone | Restore volumes from backup | Replace a stack's current data with a backup archive, after checking that the archive can be read (`scripts/restore.sh`). |
| | Uninstall / Reset | **Preview** lists, live, everything this project created on the server (services, containers, quadlet/compose and config files, volumes, networks, images, `ai-engineering-lab:` firewall rules, settings) and what's kept, without changing anything. **Uninstall / Reset** removes it all after you confirm and type `RESET`, then checks that nothing is left. Asks before deleting firewall rules and settings (backed up first). Also removes stacks a runtime switch left stopped on the inactive runtime. Keeps the runtimes (and the `RUNTIME=` record), gum, lingering, backups and anything the project didn't create. It stops before removing anything when the active runtime is installed but can't be queried. If the inactive one can't be started or queried, it names it and any stack definitions left there, removes the rest and ends in error (`scripts/reset.sh`, `--dry-run` to preview). **Remove leftovers** appears when the server still has deployed files of stacks this project no longer has (the header's Checks line flags them): it stops and removes their units, containers, networks and files, and offers to back their volumes up first, asks about each volume separately and then offers to install Tier 1 (`scripts/reset.sh --leftovers`). This includes deployments from before the `ailab-` names and the removed Caddy Proxy and Monitoring stacks. **Start fresh with Tier 1** (preview with `--dry-run`, which changes nothing) shows the installed stacks with their volumes and images, offers a backup of every volume, asks whether to **keep the data volumes (default) or delete them too**, removes every installed stack and the images the lab pulled (current and earlier versions'), installs Tier 1 and refreshes the dashboard. The runtime stays installed and active (`scripts/start-fresh.sh`). **Remove runtime** is the same option as under Container runtime. |
| | Upgrade Ubuntu release | Upgrade to the next Ubuntu release. Stops the stacks and reboots (`scripts/upgrade-os.sh`). |
| Help | Help / About / Quit | Describe each option, show the version and where settings are stored, or leave. Quitting leaves your services running. |

Options that need installed stacks (remove, logs, restart, URLs, update, upgrade, back up, restore, migrate) say so and return to the menu when there are none. Every other option works on a fresh server.

Every option is also a script in `scripts/` that you can run on its own. `scripts/destroy.sh` (remove stacks and their data, one or all installed ones; data kept with **Keep data** isn't touched by "destroy all") is available that way but isn't in the menu, because **Remove a stack** and **Reset lab** cover it.

Environment variables:

- `NO_COLOR=1` turns colors off. Colors are also off on `TERM=dumb` terminals and when output is piped.
- `AI_ENGINEERING_LAB_NO_GUM=1` uses the plain numbered menus even when gum is installed, and skips installing it on first start.
- `AI_ENGINEERING_LAB_NO_STICKY=1` lets the header scroll away instead of pinning it. It is never pinned when output isn't a terminal, the terminal can't set a scroll region, or it is shorter than 20 rows.

Pinning uses a terminal scroll region, which has a few side effects:

- Output that scrolls under the pinned header doesn't reach your terminal's scrollback.
- Resizing the window while a gum list or a long command is running can disturb the header until that finishes; it is then redrawn.
- Quitting, Ctrl+C and errors always restore normal scrolling.

### Multi-Server Deployments

The setup wizard can spread stacks across any number of servers. On the first server, pick **Create the server list** (once), enter the servers and choose where each stack runs; on the others, pick **Join** to copy that layout. **Leave multi-server mode** and **Remove a server** take servers back out. Every server keeps the same server registry, copied over SSH whenever it changes. The menu then shows which stacks belong to the current machine, and **Install all stacks for this server** installs only those. Reconfigure any time with `./ai-engineering-lab.sh --setup`. See [docs/MULTI-SERVER.md](docs/MULTI-SERVER.md).

## Container Runtime

Podman and Docker can both be installed, but **only one is active**: the one recorded as `RUNTIME=` in `.ai-engineering-lab.conf`, which runs the stacks. The other one is kept stopped and disabled at boot. Running both causes port clashes, firewall conflicts (Docker's rules can cut Podman's containers off the network) and containers that come back on their own after a reboot, and their data doesn't carry over between them.

```bash
./scripts/runtime-status.sh            # both runtimes side by side, and any conflict
./scripts/switch-runtime.sh --dry-run  # what a switch would do
./scripts/switch-runtime.sh            # move the stacks (and their data) to the other runtime
```

Installing and starting stacks checks this first: it stops when the other runtime runs containers or a port is taken, and warns when the other runtime starts at boot, when `docker` is Podman's `podman-docker` shim, or when `DOCKER_HOST` points somewhere unexpected. The policy, switching, what doesn't carry over, moving data by hand and troubleshooting are in [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md).

## Managing Services

The menu covers the everyday tasks for both runtimes: **Health check**, **View service logs**, **Restart a service** and **Service URLs**. To do the same by hand, use the commands for your active runtime (shown in the header; `./ai-engineering-lab.sh` → **About / version** also prints it).

Under **Podman** each container is a systemd user service named after it (`ailab-postgres.service`, `ailab-garage.service`, …):

```bash
systemctl --user status ailab-postgres.service      # state
systemctl --user restart ailab-postgres.service     # also: start, stop
journalctl --user -u ailab-postgres.service -f      # follow the logs
systemctl --user list-units 'podman-*' --all    # every container unit
```

Under **Docker** each stack is a compose project named after the stack, deployed to `~/.config/ai-engineering-lab/compose/<stack>/`, and each container has the same name as the Podman service without `.service`:

```bash
docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'   # all containers
docker restart ailab-postgres                                        # also: start, stop
docker logs -f --tail 50 ailab-postgres                              # follow the logs
cd ~/.config/ai-engineering-lab/compose/postgres && docker compose ps     # one stack
```

Rootful Docker needs `sudo docker …` until your login picks up the `docker` group (log out and back in after setup). Rootless Docker needs `DOCKER_HOST` set in your shell; see [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md).

## Updating

Changes to this project reach the server with `git pull`, but running services only change when the scripts re-apply them. On the server:

```bash
cd ~/ai-engineering-lab   # your clone
git pull
./ai-engineering-lab.sh              # then: Update containers → Update All
```

**Update All** (`./scripts/update.sh`) pulls the repo again, copies the quadlet or compose files and config files of each installed stack, pulls the pinned image versions and restarts the services. Stacks that aren't installed are skipped.

A `git pull` can add settings to `.env.example`. Your `.env` isn't changed, so compare the two and copy any new variables across:

```bash
diff <(grep -o '^[A-Z_]*=' .env.example | sort) \
     <(grep -o '^[A-Z_]*=' ~/.config/containers/systemd/.env | sort)
```

Lines starting with `<` are in the template but missing from your `.env`.

Other kinds of updates:

| To update | Menu option | Script |
|---|---|---|
| Images to the newest versions, beyond the pinned tags | Upgrade images to the latest versions | `./scripts/upgrade.sh` |
| Podman or Docker packages | Container runtime → Update runtime packages | `./scripts/update-runtime.sh` |
| Ubuntu packages (current release) | Update Ubuntu packages | — |
| Ubuntu release | Upgrade Ubuntu release | `./scripts/upgrade-os.sh` |

`upgrade.sh` pulls `:latest`, reads the actual version from the image's OCI label (falling back to `:latest` when there is none), records it for this server in `~/.config/ai-engineering-lab/image-pins`, updates the deployed quadlet or compose files of the lab's stacks (your own are left alone), restarts the affected services and prunes the old images. Files in the repo are never changed, so `git pull` keeps working, and later installs and updates use the recorded versions until the repo ships a different tag.

PostgreSQL is the exception: a new major version can't start on the existing data, so it stays on the repo's `postgres:17` and gets minor releases through **Update containers**. Earlier versions of `upgrade.sh` moved it to `postgres:latest`; `upgrade.sh`, `update.sh` and a stack install remove that saved version and put `postgres:17` back.

Under Podman, images can also be updated automatically with `podman auto-update`; see [docs/AUTO-UPDATE.md](docs/AUTO-UPDATE.md).

## Backup and Restore

```bash
./scripts/backup.sh                    # save stack volumes as .tar.gz archives
./scripts/restore.sh                   # replace a stack's data with a backup
./scripts/restore.sh --state           # put back only .env, the server list and image pins
./scripts/backup-schedule.sh enable    # run backups on a schedule (days and times are settings)
```

All of it is in the menu (**Back up now**, **Backup settings & schedule**, **Restore volumes from backup**), and every option, including the schedule and an off-site copy over SSH, is set there. See [docs/BACKUP.md](docs/BACKUP.md) for the settings, the off-site copy and recovering a lost server. Backups go to `/mnt/backup` by default; set `BACKUP_DEST=` in `~/.config/containers/systemd/.env` to change it (or `BACKUP_DEST=…` in the environment for one run); `restore.sh --from <dir>` restores a specific backup. They work with either runtime.

- A backup also holds `postgresql.sql.gz` (a SQL dump, because a volume copied while the database runs may not restore cleanly) and `state.tar.gz` (`.env`, the server registry, image pins; mode 600). Both can be turned off.
- A backup is saved only if the whole run succeeds. It fails, saving nothing and removing nothing, when the runtime can't be queried, an archive can't be written or no volume is found.
- The newest 7 are kept (`MAX_BACKUPS`, 1 or more). Only folders named `YYYYMMDD-HHMMSS` that hold a backup are counted and removed; anything else in the backup directory, including backups made with a `TIMESTAMP` of another form, is left alone. A single-stack backup counts as one too.
- A run that was killed outright (power loss, `kill -9`) can leave a hidden `.partial-*` folder in the backup directory. Restore ignores it; delete it by hand.
- Before touching a stack, restore reads its archives through. If one is damaged, that stack isn't stopped or changed. If a volume fails to restore after that, the others are still restored, the services are restarted, and the script ends in error naming it. Run the restore again once the cause is fixed.

## Firewall

Open or close the stack ports in UFW with the menu's **Firewall (UFW)** option or:

```bash
./scripts/ufw-setup.sh
```

The rules it adds are tagged `ai-engineering-lab:`, so **Uninstall / Reset** can find and remove them. Under rootful Docker, UFW doesn't filter published ports; see [Security Notes](#security-notes).

## Networking

- **Multi-server deployment** — spread stacks across servers, cross-server setup: [docs/MULTI-SERVER.md](docs/MULTI-SERVER.md)
- **Same LAN** — access services directly from your Mac: [docs/LAN-ACCESS.md](docs/LAN-ACCESS.md)
- **Remote access** — SSH tunnels or VPN from outside your network: [docs/REMOTE-ACCESS.md](docs/REMOTE-ACCESS.md)
- **Container networking** — how containers talk to each other within and across stacks: [docs/CONTAINER-NETWORKING.md](docs/CONTAINER-NETWORKING.md)

## How It Works

Each stack is defined twice, with the same container, volume and network names: as Podman quadlets in `quadlets/<stack>/` and as a Docker Compose file in `compose/<stack>/`. The active runtime decides which one is deployed. See [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md) for how the two runtimes differ, how to install both and switch between them, what happens to the stacks and their data, how to remove a runtime, and how to update the runtime or upgrade Ubuntu.

### Podman Quadlets

Quadlets are systemd generator files that let you define containers as systemd units. Files placed in `~/.config/containers/systemd/` are automatically converted to systemd services.

- `.container` — defines a container (image, ports, volumes, env)
- `.volume` — defines a named volume
- `.network` — defines a Podman network

After placing quadlet files, reload and start:

```bash
systemctl --user daemon-reload
systemctl --user start ailab-postgres.service
```

### Docker Compose

Each stack's `compose.yaml` is copied to `~/.config/ai-engineering-lab/compose/<stack>/` and run as the compose project `<stack>`. A `.env` symlink there points at your settings file, which compose uses for both `env_file` and `${VAR}` values.

### Networking

Each stack runs on its own network. Only explicitly published ports are reachable from outside the containers. Containers within a stack reach each other by container name.

### Data Persistence

All persistent data is stored in named volumes, kept by the runtime. Back them up with `scripts/backup.sh`; use a helper container rather than the volume's directory on disk, which isn't readable under rootful Docker.

### Auto-Start on Boot

With lingering enabled (`loginctl enable-linger $USER`, which the setup scripts turn on), Podman's units (`WantedBy=default.target`) and rootless Docker's daemon start at boot without logging in. Rootful Docker starts with the system, and the containers restart because of their `unless-stopped` policy.

## Troubleshooting

Start with the menu: the header's **Checks** section names most problems with a fix, **Health check** shows each service's state and health, and **View service logs** shows why a service stopped.

### Container won't start

Podman:

```bash
systemctl --user status <service>
journalctl --user -u <service> --no-pager -n 50
/usr/libexec/podman/quadlet --dryrun --user      # check quadlet syntax
```

Docker:

```bash
cd ~/.config/ai-engineering-lab/compose/<stack>
docker compose ps -a
docker compose logs --tail 50
docker compose config -q                         # check the compose file
```

### Permission denied errors

Podman and rootless Docker:

```bash
loginctl show-user $USER | grep Linger           # should show Linger=yes
grep $USER /etc/subuid /etc/subgid               # subordinate IDs must exist
```

Rootful Docker: `permission denied … docker.sock` means your session doesn't have the `docker` group yet. Log out and back in, or use `sudo docker`.

### Runtime not responding

```bash
systemctl --user enable --now podman.socket      # Podman socket
systemctl --user status docker                   # rootless Docker daemon
sudo systemctl status docker                     # rootful Docker daemon
```

### Port already in use

```bash
sudo ss -tlnp 'sport = :<port>'                  # what's using the port
./scripts/runtime-status.sh                      # is it the other container runtime?
```

### Logs growing too large

See [docs/LOG-MANAGEMENT.md](docs/LOG-MANAGEMENT.md) for viewing, cleaning, and limiting journal log growth.

## Uninstalling

1. **Preview** what would be removed, without changing anything:

   ```bash
   ./scripts/reset.sh --dry-run
   ```

2. **Remove the lab** with the menu's **Uninstall / Reset** or `./scripts/reset.sh`. It removes everything this project created: services, containers, quadlet and compose files, config files, volumes, networks and images, including stacks a runtime switch left stopped. It asks before deleting the `ai-engineering-lab:` firewall rules and your settings (`.env`, `.ai-engineering-lab.conf`), and backs those up first. It keeps the runtimes, gum, lingering and your backups, and never prunes: unused networks and dangling images it can't tie to the lab stay. If the active runtime is installed but not answering, it removes nothing and says why. If the inactive one can't be started or queried, it removes the rest, says what it couldn't check and ends in error; fix that and run it again. `--full` also wipes **all** of the runtime's data, not only the lab's.

3. **Remove a runtime** (optional) with **Container runtime → Remove runtime** or `./scripts/uninstall-runtime.sh` (`--dry-run` to preview). This deletes **every** container, image and volume of that runtime, including ones this project didn't create, and undoes the system changes the setup scripts made.

4. **Delete the clone:** `rm -rf ~/ai-engineering-lab`.

## Security Notes

**Where ports answer.** Before the first install, the lab decides from the server scan:

- A server that may face the internet (a public IPv4 address, or any virtual machine, since clouds often hide the public address behind NAT) publishes ports on `127.0.0.1` only. Reach them through an SSH tunnel (`ssh -L 8888:127.0.0.1:8888 you@server`) or switch to its Tailscale or private address. With several servers it uses the private address in the server list, so they can reach each other.
- A physical machine on a private network publishes on every interface.

Servers installed earlier keep publishing everywhere until you change it under **Network access**. A provider's firewall (AWS security groups, GCP, Azure, Hetzner, DigitalOcean) is separate from UFW, and Docker's published ports bypass UFW. If you bind to a Tailscale address, Docker containers may not come back after a reboot when Tailscale starts later; restart them from the menu.

**Passwords.** A new install replaces missing or `changeme_` passwords for PostgreSQL and CloudBeaver with generated ones in `.env`. Existing data keeps its password. The dashboard has no login.

- **Install from the repo you can read.** There is no `curl | bash` installer: you clone the repository and run the scripts from it, so you can read every script before running it.
- **Rootless by default.** Podman runs every container as your user under systemd. Docker can run rootless too. Rootful Docker runs containers through a root daemon that only trusted users should control ([Docker docs](https://docs.docker.com/engine/security/#docker-daemon-attack-surface)), and membership in the `docker` group grants root-level privileges ([Docker docs](https://docs.docker.com/engine/install/linux-postinstall/)).
- **What uses `sudo`:** installing packages (the runtime, gum), the firewall, enabling lingering, and Docker's setup (its apt repository, the `docker` group, rootless prerequisites). Stacks are installed and run without it.
- **Secrets live in one file:** `~/.config/containers/systemd/.env`, outside the repo. **Edit settings (.env)** creates it readable only by you (`chmod 600`). Replace every `changeme_*` password before installing anything.
- **Published ports:** 5432 (PostgreSQL), 8978 (CloudBeaver), 3900 (Garage S3; its admin port 3903 listens on 127.0.0.1 only), 4000 (LiteLLM), 8888 (JupyterLab) and 8090 (Dashboard), on the address described above. The lab has no TLS proxy: for access from outside your network use SSH tunnels or a VPN ([docs/REMOTE-ACCESS.md](docs/REMOTE-ACCESS.md)), and open only what you need with **Firewall (UFW)**.
- **Rootful Docker bypasses UFW.** Docker writes its own firewall rules, so ports it publishes are reachable even when UFW would block them ([Docker docs](https://docs.docker.com/engine/network/packet-filtering-firewalls/#docker-and-ufw)). Podman and rootless Docker publish ports as normal user processes, which UFW does filter.
- **Found a security problem?** Report it privately, as described in [SECURITY.md](SECURITY.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for how changes reach a server, the checks CI runs, the code conventions, and checklists for adding a stack, changing an image version or changing the menu.

## Project Structure

```text
├── ai-engineering-lab.sh                # Main entry point — interactive menu
├── VERSION                   # Project version shown by the menu and --version
├── README.md                 # This file
├── CHANGELOG.md              # Notable changes per version
├── CONTRIBUTING.md           # How to work on the project
├── SECURITY.md               # Supported versions, reporting a vulnerability
├── .env.example              # Template for environment variables
├── TODO.md                   # Future improvements and features
├── cspell.json               # Spell-check word list
├── .github/workflows/lint.yml # CI: ShellCheck, cspell, compose and quadlet checks, unit tests
├── tests/                    # Unit tests (bats); see tests/TEST-PLAN.md
├── docs/
│   ├── README.md             # Index of the guides below
│   ├── AUTO-UPDATE.md        # Container auto-update setup
│   ├── BACKUP.md             # Backups, schedule, off-site copy, recovery
│   ├── CONTAINER-NETWORKING.md # Container-to-container networking
│   ├── CONTAINER-RUNTIME.md  # Podman vs Docker, switching, removing, runtime/OS upgrades
│   ├── INSTALL-PODMAN.md     # Podman installation guide
│   ├── LAN-ACCESS.md         # LAN access from macOS
│   ├── LOG-MANAGEMENT.md     # Log viewing and cleanup
│   ├── MULTI-SERVER.md       # Multi-server deployment guide
│   ├── OBJECT-STORAGE.md     # Garage or an external S3 provider
│   ├── REMOTE-ACCESS.md      # Remote access setup
│   └── SERVER-SCAN.md        # Server scan and recommendations
├── scripts/
│   ├── install.sh            # Deprecated shim — runs ../ai-engineering-lab.sh
│   ├── lib-ai-engineering-lab.sh        # Shared library (stack data, UI helpers, Catppuccin theme)
│   ├── setup-podman.sh       # Podman installation and configuration
│   ├── setup-docker.sh       # Docker Engine installation (rootful or rootless)
│   ├── update-runtime.sh     # Update the runtime packages / pin a Docker version
│   ├── switch-runtime.sh     # Switch the active runtime and move the stacks (--dry-run, --fresh, --rollback)
│   ├── runtime-status.sh     # Both runtimes side by side, and one-active-runtime conflicts
│   ├── uninstall-runtime.sh  # Completely remove Podman or Docker (--dry-run, --verify)
│   ├── upgrade-os.sh         # Ubuntu release upgrade (latest LTS or latest)
│   ├── setup-servers.sh      # Server configuration wizard
│   ├── install-gum.sh        # Optional gum terminal UI installer
│   ├── install-*.sh          # Per-stack installers
│   ├── health.sh             # Service health checker with table output
│   ├── scan-server.sh        # Scan this machine and save its server profile (--json, --profile)
│   ├── lib-server-profile.sh # The scan and the saved profile, sourced by the shared library
│   ├── lib-recommend.sh      # What to install on a server, from its profile
│   ├── lib-access.sh         # Where ports are published, and new passwords
│   ├── network-access.sh     # Choose the address ports are published on
│   ├── update.sh             # Update containers and configs (re-pull pinned versions)
│   ├── upgrade.sh            # Upgrade images to the latest available version
│   ├── backup.sh             # Volume backup tool (also --scheduled, --test-remote, --push)
│   ├── backup-schedule.sh    # Turn the scheduled backup (a systemd user timer) on or off
│   ├── restore.sh            # Volume restore tool
│   ├── destroy.sh            # Stack removal with volume/image cleanup
│   ├── reset.sh              # Uninstall / reset: remove everything the lab created (--dry-run to preview)
│   ├── start-fresh.sh        # Remove the stacks and images, then install Tier 1 (--dry-run to preview)
│   ├── catalog.sh            # Print the stack catalog as JSON
│   ├── migrate.sh            # Migrate stacks between servers
│   ├── sync-servers.sh       # Copy the server registry to every server (--check to compare, --force to settle a conflict)
│   ├── servers.sh            # List, check, add and remove servers (multi-server)
│   └── ufw-setup.sh          # Firewall management
├── compose/                  # Docker Compose definitions (same stacks as quadlets/)
├── quadlets/                 # Podman quadlet definitions
│   ├── shared/               # The ailab-net network
│   ├── postgres/
│   ├── object-storage/
│   ├── llm/
│   ├── jupyter/
│   └── dashboard/
├── images/                   # Images built on the server (JupyterLab's Dockerfile and package lock)
├── assets/                   # Files an installer writes into a volume (JupyterLab's quickstart notebook)
└── configs/                  # Configuration files
    ├── object-storage/
    ├── llm/
    ├── jupyter/
    └── dashboard/
```

## License

[MIT](LICENSE)
