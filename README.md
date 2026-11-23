# Homelab Containers

Container infrastructure for a home server using **Podman Quadlets** (default) or **Docker Compose** on Ubuntu 24.04 LTS or newer. With Podman, all services run rootless under systemd; Docker can run rootful or rootless. Each server uses one runtime, chosen once at setup — see [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md).

## Architecture

```text
┌─────────────────────────────────────────────────┐
│  Your Server · Ubuntu 24.04 LTS · Podman 4.9+   │
│                                                  │
│  ┌──────────────┐  ┌──────────────┐             │
│  │ PostgreSQL   │  │ Web Server   │             │
│  │  postgres    │  │  caddy :8080 │             │
│  │  :5432       │  │  node.js     │             │
│  │  pgadmin     │  │              │             │
│  │  :5050       │  │              │             │
│  └──────────────┘  └──────────────┘             │
│                                                  │
│  ┌──────────────┐  ┌──────────────┐             │
│  │ MongoDB      │  │ Python       │             │
│  │  mongod      │  │  python      │             │
│  │  :27017      │  │  :8100       │             │
│  └──────────────┘  └──────────────┘             │
│                                                  │
│  ┌──────────────┐  ┌──────────────┐             │
│  │ Ollama (LLM) │  │ JupyterHub   │             │
│  │  ollama      │  │  jupyterhub  │             │
│  │  :11434      │  │  :8000       │             │
│  └──────────────┘  └──────────────┘             │
│                                                  │
│  ┌──────────────┐  ┌──────────────┐             │
│  │ Dashboard    │  │ Caddy Proxy  │             │
│  │  dashboard   │  │  caddy-proxy │             │
│  │  :8090       │  │  :8443 (TLS) │             │
│  └──────────────┘  └──────────────┘             │
│                                                  │
│  ┌──────────────┐                               │
│  │ Monitoring   │                               │
│  │  prometheus  │                               │
│  │  :9090       │                               │
│  │  grafana     │                               │
│  │  :3000       │                               │
│  └──────────────┘                               │
└─────────────────────────────────────────────────┘
```

## Container Stacks

| Stack          | Containers        | Ports      | Description                                                             |
|----------------|-------------------|------------|-------------------------------------------------------------------------|
| **PostgreSQL** | postgres, pgadmin | 5432, 5050 | Relational database with web admin                                      |
| **MongoDB**    | mongo             | 27017      | Document database with auth                                             |
| **Ollama**     | ollama            | 11434      | Local LLM inference (CPU or GPU)                                        |
| **Web Server** | caddy, node       | 8080       | Caddy reverse proxy + Node.js backend                                   |
| **Python**     | python            | 8100       | Python backend (FastAPI/Flask/Django) — [guide](docs/PYTHON-BACKEND.md) |
| **JupyterHub** | jupyterhub        | 8000       | Multi-user notebooks (Python + R)                                       |
| **Dashboard**  | dashboard         | 8090       | Web dashboard with service health, config, and docs                     |
| **Caddy Proxy** | caddy-proxy      | 8443       | TLS reverse proxy for all services — [guide](docs/HTTPS-SETUP.md)      |
| **Monitoring** | prometheus, grafana, node-exporter | 9090, 3000 | Metrics collection and dashboards               |

## Requirements

- **OS:** Ubuntu Server 24.04 LTS or newer (the scripts use `apt`, systemd and bash 5; other distros and macOS are not supported)
- **Container runtime:** Podman 4.9+ (default) or Docker Engine with the compose plugin. The setup scripts below install either one.
- **systemd user lingering** for rootless Podman/Docker, so services start at boot (the setup scripts turn it on)
- **Memory:** 4 GB RAM minimum, 8 GB+ if you run Ollama
- **Access:** a user account with `sudo` (for installing packages and the firewall), and `git`
- **Optional:** [gum](https://github.com/charmbracelet/gum) for arrow-key menus and spinners. Everything works without it. Install it with `./scripts/install-gum.sh`, or let `setup-podman.sh` do it.

## Quick Start

On the server, as your normal (non-root) user:

```bash
git clone https://github.com/orue/homelab-containers.git
cd homelab-containers
./homelab.sh
```

`homelab.sh` is the main entry point. It opens the menu straight away, even on a fresh server with nothing installed; the header shows what's missing. From there:

1. Choose **Edit settings (.env)**. It creates `~/.config/containers/systemd/.env` from `.env.example` and opens it in your editor. Replace every `changeme_*` password before you install anything.
2. Choose **Container runtime → Set up runtime** (or go straight to **Install a stack**, which asks first). Pick Podman or Docker: an installed runtime is offered as the default, and if both are installed you pick one and the other is left alone. The choice is saved (`RUNTIME=` in `.homelab.conf`) and used from then on; switching later means starting over (see [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md#starting-over-with-a-different-runtime)). You can also run `./scripts/setup-podman.sh` or `./scripts/setup-docker.sh` directly.
3. Choose **Service URLs** to see where each service is.

Running several servers? Choose **Configure servers** first (or run `./homelab.sh --setup`). Without it the menu assumes a single server.

You can run `homelab.sh` from any directory, or link it onto your `PATH`:

```bash
ln -s "$PWD/homelab.sh" ~/.local/bin/homelab
```

Other options:

```bash
./homelab.sh --setup     # re-run the server setup wizard
./homelab.sh --help      # usage
./homelab.sh --version   # version
```

> **Settings live outside the repo.** Containers read only `~/.config/containers/systemd/.env`. The `.env.example` in the project root is a template, and editing it has no effect. When a `git pull` adds new variables to the template, copy them into your `.env`.

> **Upgrading from an older checkout?** The menu used to be `./scripts/install.sh`. That path still works but prints a deprecation notice and will be removed in a future release.

## Menu Reference

The header always has four labeled sections in the same order and layout, whether or not anything is installed. Every value is read live each time the menu is drawn:

- **Host**: hostname and IP, OS and kernel, CPU (cores and load), RAM and disk use, server mode (and the configured servers, or "servers not configured"), and the project version and git commit.
- **Runtime**: this project's runtime and its version (e.g. "Podman 4.9.3"). Empty before setup. If the other runtime is installed, a dimmed "also installed, not used" note; if the recorded runtime is missing, an error (with the fix under **Checks**).
- **Checks**: runtime ready, lingering, `.env`, gum, with a hint under anything that needs fixing. Empty when nothing is installed or configured.
- **Services**: a summary, a legend and every installed service with its state, read from `systemctl --user` (Podman) or `docker ps` (Docker). Empty when no stacks are installed. When states can't be read (Docker daemon stopped, no systemd user session) it says **unknown** and why.

With gum, use the arrow keys and Enter, and Esc to go back (Esc on the main menu quits). Without gum, type the option number. `b` goes back, `q` quits from any screen, and `h` shows help. Options marked **(destructive)** ask for confirmation first and can delete data.

| Group | Option | What it does |
|---|---|---|
| Stacks | Install a stack | Install or reinstall one stack. Before setup it first asks for the runtime (as **Set up runtime**); afterwards it uses the recorded one and stops if it's missing. |
| | Install all stacks for this server | Install every stack assigned to this server (all of them on a single server). Starts with the same runtime step. |
| | Remove a stack | Remove one stack. Choose **Keep data** (volumes and images stay, so a reinstall picks the data back up) or **Delete everything** (also deletes its volumes and images). |
| Services | Health check | Table of each service's state, health check and port (`scripts/health.sh`). |
| | Service URLs | Web and network addresses of the installed services, including HTTPS URLs when Caddy Proxy is installed. |
| | View service logs | Last 50 log lines of a service, then optionally follow them live. |
| | Restart a service | Restart one service or all of them, for example after editing `.env`. |
| | Resource usage | Disk, memory, image and per-stack volume usage. |
| Maintenance | Update containers | Re-pull the pinned image versions and restart what changed (`scripts/update.sh`). |
| | Upgrade images to the latest versions | Look up the newest image versions, update the pinned tags and restart (`scripts/upgrade.sh`). |
| | Back up volumes | Save stack volumes as `.tar.gz` archives (`scripts/backup.sh`). |
| | Edit settings (.env) | Open your `.env` in `$VISUAL`/`$EDITOR` (or nano/vim/vi). Creates it from the template if it doesn't exist. |
| System | Configure servers | Single- or multi-server mode and which stacks run on which server (`scripts/setup-servers.sh`). |
| | Migrate a stack to another server | Move a stack and its data to another server over SSH (`scripts/migrate.sh`). |
| | Firewall (UFW) | Open or close the stack ports in UFW (`scripts/ufw-setup.sh`). |
| | Update Ubuntu packages | `apt update` + `apt upgrade` for the current release (security and bug fixes). Works with nothing installed; held packages, such as a pinned Docker version, stay held. |
| Container runtime | Set up runtime | Only before a runtime is chosen. Choose Podman (Ubuntu's apt) or Docker (Docker's apt repo, rootful or rootless) once for this server and set it up (lingering, rootless setup, socket). An installed runtime is offered as the default and set up, not reinstalled. |
| | Check / repair runtime | After setup. Check this project's runtime and re-run its setup script. |
| | Update runtime packages | After setup. Update this project's runtime, or pin a Docker version (`scripts/update-runtime.sh`). |
| | Uninstall runtime | After setup. **Preview**, **Uninstall** or **Verify** the complete removal of this project's runtime: data, packages, leftover files, interfaces, firewall chains and the project's system changes, with a log and a final check. Clears the runtime record. Blocked while stacks use it (`scripts/uninstall-runtime.sh`). This is how you start over with the other runtime — see [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md#starting-over-with-a-different-runtime). |
| Danger zone | Restore volumes from backup | Replace a stack's current data with a backup archive (`scripts/restore.sh`). |
| | Uninstall / Reset | **Preview** lists, live, everything this project created on the server (services, containers, quadlet/compose and config files, volumes, networks, images, `homelab:` firewall rules, settings) and what's kept, without changing anything. **Uninstall / Reset** removes it all after you confirm and type `RESET`, then checks that nothing is left. Asks before deleting firewall rules and settings (backed up first). Keeps the runtime (and its `RUNTIME=` record), gum, lingering, backups and anything the project didn't create (`scripts/reset.sh`, `--dry-run` to preview). |
| | Upgrade Ubuntu release | Upgrade to the next Ubuntu release. Stops the stacks and reboots (`scripts/upgrade-os.sh`). |
| Help | Help / About / Quit | Describe each option, show the version and where settings are stored, or leave. Quitting leaves your services running. |

Options that need installed stacks (remove, logs, restart, URLs, update, upgrade, back up, restore, migrate) say so and return to the menu when there are none. Every other option works on a fresh server.

Every option is also a script in `scripts/` that you can run on its own. `scripts/destroy.sh` (remove stacks and their data, including "destroy all") is available that way but isn't in the menu, because **Remove a stack** and **Reset lab** cover it.

Environment variables:

- `NO_COLOR=1` turns colors off. Colors are also off on `TERM=dumb` terminals and when output is piped.
- `HOMELAB_NO_GUM=1` uses the plain numbered menus even when gum is installed.

### Multi-Server Deployments

The setup wizard can spread stacks across several servers. Run it on each server, pick **Multi-server**, define the servers and assign stacks to them. The menu then shows which stacks belong to the current machine, and **Install all stacks for this server** installs only those. Reconfigure any time with `./homelab.sh --setup`. See [docs/MULTI-SERVER.md](docs/MULTI-SERVER.md).

## How It Works

### Podman Quadlets

> Using Docker instead? Each stack also has a `compose/<stack>/compose.yaml` with the same container, volume and network names. See [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md) for how the two runtimes differ, the one-runtime rule, how to start over with the other runtime, and how to update the runtime or upgrade Ubuntu.

Quadlets are systemd generator files that let you define containers as systemd units. Files placed in `~/.config/containers/systemd/` are automatically converted to systemd services.

- `.container` — defines a container (image, ports, volumes, env)
- `.volume` — defines a named volume
- `.network` — defines a Podman network

After placing quadlet files, reload and start:

```bash
systemctl --user daemon-reload
systemctl --user start postgresql.service
```

### Networking

Each stack runs on its own isolated Podman network. Only explicitly published ports are accessible from the host. Containers within a stack communicate using container names as hostnames.

### Data Persistence

All persistent data is stored in named Podman volumes. Volume data lives under Podman's storage directory. Backups can be created with `scripts/backup.sh`.

### Auto-Start on Boot

With `loginctl enable-linger $USER` and `WantedBy=default.target` in each quadlet, all containers start automatically when the server boots — no root login or cron required.

### Auto-Update

Container images can be automatically updated using `podman auto-update`. See [docs/AUTO-UPDATE.md](docs/AUTO-UPDATE.md) for setup and configuration.

### Upgrade to Latest Version

To upgrade a stack's images to the newest available version (beyond the pinned tag):

```bash
./scripts/upgrade.sh
```

Pick a stack or "Upgrade All" from the menu. The script:

1. Pulls `:latest` from the registry
2. Detects the actual version from the image's OCI label (e.g. `0.18.0`) — falls back to `:latest` if no label is found
3. Updates all references in the quadlet files, `lib-homelab.sh`, and `update.sh`
4. Reloads systemd and restarts the affected services
5. Prunes dangling old images

This is also available in the menu under **Upgrade images to the latest versions**.

## Service Management

```bash
# Check status of a service
systemctl --user status postgresql.service

# Stop a service
systemctl --user stop postgresql.service

# Start a service
systemctl --user start postgresql.service

# Restart a service
systemctl --user restart postgresql.service

# View logs
journalctl --user -u postgresql.service -f

# List all container services
systemctl --user list-units 'podman-*' --all
```

## Firewall

Open ports for remote access using the UFW helper:

```bash
./scripts/ufw-setup.sh
```

## Backup

Back up container volumes to an external drive:

```bash
./scripts/backup.sh
```

See the script for per-container and full backup options.

## Networking

- **Multi-server deployment** — spread stacks across servers, cross-server setup: [docs/MULTI-SERVER.md](docs/MULTI-SERVER.md)
- **Same LAN** — access services directly from your Mac: [docs/LAN-ACCESS.md](docs/LAN-ACCESS.md)
- **Remote access** — SSH tunnels or VPN from outside your network: [docs/REMOTE-ACCESS.md](docs/REMOTE-ACCESS.md)
- **Container networking** — how containers talk to each other within and across stacks: [docs/CONTAINER-NETWORKING.md](docs/CONTAINER-NETWORKING.md)
- **HTTPS/TLS** — Caddy reverse proxy with internal CA: [docs/HTTPS-SETUP.md](docs/HTTPS-SETUP.md)

## Troubleshooting

### Container won't start

```bash
# Check systemd generator output
systemctl --user status <service>
journalctl --user -u <service> --no-pager -n 50

# Verify quadlet syntax
/usr/libexec/podman/quadlet --dryrun --user
```

### Permission denied errors

```bash
# Ensure lingering is enabled
loginctl show-user $USER | grep Linger
# Should show Linger=yes

# Check subuid/subgid mappings
grep $USER /etc/subuid /etc/subgid
```

### Port already in use

```bash
# Find what's using the port
ss -tlnp | grep <port>
```

### Logs growing too large

See [docs/LOG-MANAGEMENT.md](docs/LOG-MANAGEMENT.md) for viewing, cleaning, and limiting journal log growth.

### Podman socket not available

```bash
systemctl --user enable --now podman.socket
systemctl --user status podman.socket
```

## Project Structure

```text
├── homelab.sh                # Main entry point — interactive menu
├── VERSION                   # Project version shown by the menu and --version
├── README.md                 # This file
├── .env.example              # Template for environment variables
├── IMPLEMENTATION-PLAN.md    # UX/UI overhaul plan and progress
├── TODO.md                   # Future improvements and features
├── cspell.json               # Spell-check word list
├── docs/
│   ├── AUTO-UPDATE.md        # Container auto-update setup
│   ├── CONTAINER-NETWORKING.md # Container-to-container networking
│   ├── CONTAINER-RUNTIME.md  # Podman vs Docker, the one-runtime rule, runtime/OS upgrades
│   ├── HTTPS-SETUP.md        # TLS reverse proxy setup
│   ├── INSTALL-PODMAN.md     # Podman installation guide
│   ├── LAN-ACCESS.md         # LAN access from macOS
│   ├── LOG-MANAGEMENT.md     # Log viewing and cleanup
│   ├── MULTI-SERVER.md       # Multi-server deployment guide
│   ├── OLLAMA.md             # Ollama LLM setup and usage
│   ├── PYTHON-BACKEND.md     # Python backend guide
│   └── REMOTE-ACCESS.md      # Remote access setup
├── examples/
│   └── python-fastapi/       # Sample FastAPI app
├── scripts/
│   ├── install.sh            # Deprecated shim — runs ../homelab.sh
│   ├── lib-homelab.sh        # Shared library (stack data, UI helpers, Catppuccin theme)
│   ├── setup-podman.sh       # Podman installation and configuration
│   ├── setup-docker.sh       # Docker Engine installation (rootful or rootless)
│   ├── update-runtime.sh     # Update the runtime packages / pin a Docker version
│   ├── uninstall-runtime.sh  # Completely remove this project's runtime (--dry-run, --verify)
│   ├── upgrade-os.sh         # Ubuntu release upgrade (latest LTS or latest)
│   ├── setup-servers.sh      # Server configuration wizard
│   ├── install-gum.sh        # Optional gum terminal UI installer
│   ├── install-*.sh          # Per-stack installers
│   ├── health.sh             # Service health checker with table output
│   ├── update.sh             # Update containers and configs (re-pull pinned versions)
│   ├── upgrade.sh            # Upgrade images to the latest available version
│   ├── backup.sh             # Volume backup tool
│   ├── restore.sh            # Volume restore tool
│   ├── destroy.sh            # Stack removal with volume/image cleanup
│   ├── reset.sh              # Uninstall / reset: remove everything the lab created (--dry-run to preview)
│   ├── migrate.sh            # Migrate stacks between servers
│   └── ufw-setup.sh          # Firewall management
├── compose/                  # Docker Compose definitions (same stacks as quadlets/)
├── quadlets/                 # Podman quadlet definitions
│   ├── postgresql/
│   ├── webserver/
│   ├── mongodb/
│   ├── ollama/
│   ├── jupyterhub/
│   ├── python/
│   ├── dashboard/
│   ├── caddy-proxy/
│   └── monitoring/
└── configs/                  # Configuration files
    ├── webserver/
    ├── jupyterhub/
    ├── mongodb/
    ├── dashboard/
    ├── caddy-proxy/
    └── monitoring/
```

## License

[MIT](LICENSE)
