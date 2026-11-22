# Homelab Containers

Container infrastructure for a home server using **Podman Quadlets** (default) or **Docker Compose** on Ubuntu 24.04 LTS or newer. With Podman, all services run rootless under systemd; Docker can run rootful or rootless. Switch between them at any time — see [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md).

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

## Prerequisites

- Ubuntu 24.04 LTS Server or newer
- Podman 4.9+ (see [docs/INSTALL-PODMAN.md](docs/INSTALL-PODMAN.md)) — or Docker Engine via `./scripts/setup-docker.sh` (see [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md))
- systemd with user lingering enabled
- At least 4 GB RAM (8+ GB recommended for Ollama)
- **Optional:** [gum](https://github.com/charmbracelet/gum) for enhanced terminal UI (fuzzy menus, spinners, styled output). All scripts work without it — gum only enhances the experience. Install with `./scripts/install-gum.sh` or during `./scripts/setup-podman.sh`.

## Quick Start

1. **Install a container runtime** — Podman with `./scripts/setup-podman.sh` (see [docs/INSTALL-PODMAN.md](docs/INSTALL-PODMAN.md)), or Docker with `./scripts/setup-docker.sh`

2. **Clone this repo:**

   ```bash
   git clone https://github.com/orue/homelab-containers.git
   cd homelab-containers
   ```

3. **Copy and edit the environment file:**

   ```bash
   cp .env.example ~/.config/containers/systemd/.env
   vim ~/.config/containers/systemd/.env   # set your real passwords
   ```

   > **Important:** Containers read ONLY from `~/.config/containers/systemd/.env`. The `.env.example` in the project root is just a template — editing it has no effect on running services. When new variables are added to the template (after a `git pull`), add them to your copy manually.

4. **Run the interactive installer:**

   ```bash
   ./scripts/install.sh
   ```

   On first run, the setup wizard asks whether you're using a single server or multiple. Pick your stacks and go. The same installer handles both — no separate steps needed.

### Multi-Server Deployments

The installer has built-in support for spreading stacks across multiple servers. During setup, choose "Multi-server" to define your servers and assign stacks to each one. The menu then shows which stacks belong to the current machine, and "Install ALL" only installs what's assigned here. You can reconfigure at any time with `./scripts/install.sh --setup`. See [docs/MULTI-SERVER.md](docs/MULTI-SERVER.md) for details.

## How It Works

### Podman Quadlets

> Using Docker instead? Each stack also has a `compose/<stack>/compose.yaml` with the same container, volume and network names. See [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md) for how the two runtimes differ, how to switch, and how to update the runtime or upgrade Ubuntu.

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

This is also available from the main menu under **Upgrade to latest**.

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
├── README.md                 # This file
├── .env.example              # Template for environment variables
├── IMPLEMENTATION-PLAN.md    # UX/UI overhaul plan and progress
├── TODO.md                   # Future improvements and features
├── cspell.json               # Spell-check word list
├── docs/
│   ├── AUTO-UPDATE.md        # Container auto-update setup
│   ├── CONTAINER-NETWORKING.md # Container-to-container networking
│   ├── CONTAINER-RUNTIME.md  # Podman vs Docker, switching, runtime/OS upgrades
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
│   ├── install.sh            # Interactive installer (runs setup wizard on first use)
│   ├── lib-homelab.sh        # Shared library (stack data, UI helpers, Catppuccin theme)
│   ├── setup-podman.sh       # Podman installation and configuration
│   ├── setup-docker.sh       # Docker Engine installation (rootful or rootless)
│   ├── switch-runtime.sh     # Move the lab between Podman and Docker
│   ├── update-runtime.sh     # Update the runtime packages / pin a Docker version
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
│   ├── reset.sh              # Lab reset: remove all stacks (optionally all runtime data/settings)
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

MIT
