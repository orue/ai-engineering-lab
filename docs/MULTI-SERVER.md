# Multi-Server Deployment

This guide covers deploying homelab containers across multiple servers on your LAN.

> **Single-server setup?** You can run everything on one machine — just run `./scripts/install.sh` and choose "Single server" during setup.

## Setup

The easiest way to configure a multi-server deployment is through the setup wizard:

```bash
./scripts/install.sh --setup
```

The wizard will ask you to:
1. Choose multi-server mode
2. Define your servers (name and IP for each)
3. Assign stacks to each server (any stack can go on any server)
4. Identify which server you're currently on

It saves the config to `~/.config/containers/systemd/.homelab.conf` and updates your `.env` with cross-server host variables. Run it again any time to reconfigure.

## Per-Server Install Steps

### All servers

1. Install Podman — follow [INSTALL-PODMAN.md](INSTALL-PODMAN.md)
2. Clone the repo:
   ```bash
   git clone https://github.com/orue/homelab-containers.git
   cd homelab-containers
   ```
3. Copy and edit the environment file:
   ```bash
   cp .env.example ~/.config/containers/systemd/.env
   # Fill in passwords
   ```
4. Run the setup wizard:
   ```bash
   ./scripts/install.sh --setup
   ```
5. Install stacks — the installer shows which stacks belong to this server:
   ```bash
   ./scripts/install.sh
   # Option 7 ("Install ALL") only installs stacks assigned to this server
   ```

Repeat on each server, selecting the correct "this machine" during setup.

## Cross-Server Communication

Apps on one server reach services on another through **LAN IP and published ports**. The setup wizard sets `POSTGRES_HOST`, `MONGO_HOST`, and `OLLAMA_HOST` in your `.env` automatically.

> **Important:** `host.containers.internal` only resolves to the **same host**. For cross-server connections, use the remote server's LAN IP or the environment variables from `.env`.

### Example: Python → PostgreSQL (different server)

```python
import os

# Uses POSTGRES_HOST from .env (set by the setup wizard)
db_host = os.environ.get("POSTGRES_HOST", "host.containers.internal")
DATABASE_URL = f"postgresql://postgres:password@{db_host}:5432/mydb"
```

### Example: Python → MongoDB (different server)

```python
import os

mongo_host = os.environ.get("MONGO_HOST", "host.containers.internal")
MONGO_URL = f"mongodb://admin:password@{mongo_host}:27017/"
```

### Example: Python → Ollama (different server)

```python
import os

ollama_host = os.environ.get("OLLAMA_HOST", "host.containers.internal")
response = requests.post(
    f"http://{ollama_host}:11434/api/generate",
    json={"model": "llama3", "prompt": "Hello!"},
)
```

## Firewall Rules

Open the required ports on each server for LAN access. Only open ports for the stacks that server hosts:

```bash
# Database / compute stacks
sudo ufw allow from 10.0.0.0/24 to any port 5432 proto tcp   # PostgreSQL
sudo ufw allow from 10.0.0.0/24 to any port 5050 proto tcp   # pgAdmin
sudo ufw allow from 10.0.0.0/24 to any port 27017 proto tcp  # MongoDB
sudo ufw allow from 10.0.0.0/24 to any port 11434 proto tcp  # Ollama API

# Application stacks
sudo ufw allow from 10.0.0.0/24 to any port 8080 proto tcp   # Caddy
sudo ufw allow from 10.0.0.0/24 to any port 8100 proto tcp   # Python Backend
sudo ufw allow from 10.0.0.0/24 to any port 8000 proto tcp   # JupyterHub
sudo ufw allow from 10.0.0.0/24 to any port 8090 proto tcp   # Dashboard
```

Adjust the subnet (`10.0.0.0/24`) to match your network.

## Verification

### From one server — check connectivity to another

```bash
# Replace your-server-ip with the remote server's actual IP

# PostgreSQL
pg_isready -h your-server-ip -p 5432
# or
nc -zv your-server-ip 5432

# MongoDB
nc -zv your-server-ip 27017

# Ollama
curl http://your-server-ip:11434/api/tags
```

### From your Mac — check any server

```bash
curl http://your-server-ip:5050    # pgAdmin
curl http://your-server-ip:11434   # Ollama
curl http://your-server-ip:8080    # Caddy
curl http://your-server-ip:8100    # Python Backend
curl http://your-server-ip:8000    # JupyterHub
```

## Service Reference

| Service | Port | Protocol |
|---------|------|----------|
| PostgreSQL | 5432 | TCP |
| pgAdmin | 5050 | HTTP |
| MongoDB | 27017 | TCP |
| Ollama API | 11434 | HTTP |
| Web Server | 8080 | HTTP |
| Python Backend | 8100 | HTTP |
| JupyterHub | 8000 | HTTP |
| Dashboard | 8090 | HTTP |

## Related Docs

- [LAN-ACCESS.md](LAN-ACCESS.md) — accessing services from your Mac
- [CONTAINER-NETWORKING.md](CONTAINER-NETWORKING.md) — intra-host and cross-host networking details
- [REMOTE-ACCESS.md](REMOTE-ACCESS.md) — SSH tunnels and VPN for remote access
- [PYTHON-BACKEND.md](PYTHON-BACKEND.md) — Python app cross-server connection examples
