# Homelab Containers

Container infrastructure for a home server using **Podman Quadlets** on Ubuntu 24.04 LTS. All services run rootless under systemd, with persistent data stored in `$HOME/containers`.

## Architecture

```
┌─────────────────────────────────────┐       ┌─────────────────────────────────────┐
│  Server 1 (10.0.0.x) — Data/Compute│       │  Server 2 (10.0.0.x) — Apps         │
│  Ubuntu 24.04 LTS · Podman 5.8+    │       │  Ubuntu 24.04 LTS · Podman 5.8+     │
│                                     │       │                                     │
│  ┌─────────────────┐               │       │  ┌─────────────────┐               │
│  │  PostgreSQL      │               │       │  │  Web Server     │               │
│  │  ┌───────────┐  │               │       │  │  ┌───────────┐  │               │
│  │  │ postgres  │  │               │       │  │  │   nginx   │  │               │
│  │  │  :5432    │  │               │       │  │  │   :8080   │  │               │
│  │  ├───────────┤  │               │       │  │  ├───────────┤  │               │
│  │  │  pgadmin  │  │               │       │  │  │  node.js  │  │               │
│  │  │  :5050    │  │               │       │  │  │ (internal)│  │               │
│  │  └───────────┘  │               │       │  │  └───────────┘  │               │
│  │ postgresql.net  │               │       │  │ webserver.net   │               │
│  └─────────────────┘               │       │  └─────────────────┘               │
│                                     │       │                                     │
│  ┌─────────────────┐               │       │  ┌─────────────────┐               │
│  │  MongoDB        │               │  LAN  │  │  Python Backend │               │
│  │  ┌───────────┐  │               │       │  │  ┌───────────┐  │               │
│  │  │  mongod   │  │               │◄─────►│  │  │  python   │  │               │
│  │  │  :27017   │  │               │       │  │  │  :8100    │  │               │
│  │  └───────────┘  │               │10.0.0 │  │  └───────────┘  │               │
│  │  mongodb.network│               │.0/24  │  │  python.network │               │
│  └─────────────────┘               │       │  └─────────────────┘               │
│                                     │       │                                     │
│  ┌─────────────────┐               │       │  ┌─────────────────┐               │
│  │  Ollama (LLM)   │               │       │  │  JupyterHub     │               │
│  │  ┌───────────┐  │               │       │  │  ┌───────────┐  │               │
│  │  │  ollama   │  │               │       │  │  │jupyterhub │  │               │
│  │  │  :11434   │  │               │       │  │  │  :8000    │  │               │
│  │  └───────────┘  │               │       │  │  └───────────┘  │               │
│  │  ollama.network │               │       │  │ jupyterhub.net  │               │
│  └─────────────────┘               │       │  └─────────────────┘               │
└─────────────────────────────────────┘       └─────────────────────────────────────┘
```

## Container Stacks

| Stack | Server | Containers | Ports | Description |
|-------|--------|-----------|-------|-------------|
| **PostgreSQL** | 1 | postgres, pgadmin | 5432, 5050 | Relational database with web admin |
| **MongoDB** | 1 | mongo | 27017 | Document database with auth |
| **Ollama** | 1 | ollama | 11434 | Local LLM inference (CPU or GPU) |
| **Web Server** | 2 | nginx, node | 8080 | Nginx reverse proxy + Node.js backend |
| **Python** | 2 | python | 8100 | Python backend (FastAPI/Flask/Django) — [guide](docs/PYTHON-BACKEND.md) |
| **JupyterHub** | 2 | jupyterhub | 8000 | Multi-user notebooks (Python + R) |

## Prerequisites

- Ubuntu 24.04 LTS Server
- Podman 5.8+ (see [docs/INSTALL-PODMAN.md](docs/INSTALL-PODMAN.md))
- systemd with user lingering enabled
- At least 4 GB RAM (8+ GB recommended for Ollama)

## Quick Start

1. **Install Podman** — follow [docs/INSTALL-PODMAN.md](docs/INSTALL-PODMAN.md)

2. **Clone this repo:**
   ```bash
   git clone https://github.com/orue/homelab-containers.git
   cd homelab-containers
   ```

3. **Copy and edit the environment file:**
   ```bash
   cp .env.example ~/.config/containers/systemd/.env
   # Edit with your passwords and settings
   ```

4. **Run the interactive installer on each server:**
   ```bash
   # On Server 1 — install data/compute stacks
   ./scripts/install-postgresql.sh
   ./scripts/install-mongodb.sh
   ./scripts/install-ollama.sh

   # On Server 2 — install app stacks
   ./scripts/install-webserver.sh
   ./scripts/install-python.sh
   ./scripts/install-jupyterhub.sh
   ```

   Or use the interactive installer (install only the stacks relevant to each server):
   ```bash
   ./scripts/install.sh
   ```

   For multi-server deployment details, see [docs/MULTI-SERVER.md](docs/MULTI-SERVER.md).

## How It Works

### Podman Quadlets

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

- **Multi-server deployment** — two-server layout, cross-server setup, and verification: [docs/MULTI-SERVER.md](docs/MULTI-SERVER.md)
- **Same LAN** — access services directly from your Mac: [docs/LAN-ACCESS.md](docs/LAN-ACCESS.md)
- **Remote access** — SSH tunnels or VPN from outside your network: [docs/REMOTE-ACCESS.md](docs/REMOTE-ACCESS.md)
- **Container networking** — how containers talk to each other within and across stacks: [docs/CONTAINER-NETWORKING.md](docs/CONTAINER-NETWORKING.md)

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

### Podman socket not available
```bash
systemctl --user enable --now podman.socket
systemctl --user status podman.socket
```

## Project Structure

```
├── README.md                 # This file
├── .env.example              # Template for environment variables
├── docs/
│   ├── CONTAINER-NETWORKING.md # Container-to-container networking
│   ├── INSTALL-PODMAN.md     # Podman installation guide
│   ├── LAN-ACCESS.md         # LAN access from macOS
│   ├── MULTI-SERVER.md       # Multi-server deployment guide
│   ├── PYTHON-BACKEND.md     # Python backend guide
│   └── REMOTE-ACCESS.md      # Remote access setup
├── examples/
│   └── python-fastapi/       # Sample FastAPI app
├── scripts/
│   ├── install.sh            # Interactive installer
│   ├── ufw-setup.sh          # Firewall management
│   ├── backup.sh             # Volume backup tool
│   └── install-*.sh          # Per-stack installers
├── quadlets/                 # Podman quadlet definitions
│   ├── postgresql/
│   ├── webserver/
│   ├── mongodb/
│   ├── ollama/
│   ├── jupyterhub/
│   └── python/
└── configs/                  # Configuration files
    ├── nginx/
    ├── jupyterhub/
    └── mongodb/
```

## License

MIT
