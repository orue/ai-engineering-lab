# Multi-Server Deployment

This guide covers deploying homelab containers across two servers on a `10.0.0.0/24` LAN.

> **Single-server setup?** You can run everything on one machine — just skip the cross-server configuration. Use `host.containers.internal` for inter-stack connections.

## Server Layout

| Server | Role | IP | Stacks |
|--------|------|-----|--------|
| **Server 1** | Data / Compute | `10.0.0.x` | PostgreSQL, MongoDB, Ollama |
| **Server 2** | Applications | `10.0.0.x` | Web Server (Nginx + Node), Python Backend, JupyterHub |

Replace `10.0.0.x` with your actual server IPs throughout this guide.

## Per-Server Install Steps

### Both servers

1. Install Podman — follow [INSTALL-PODMAN.md](INSTALL-PODMAN.md)
2. Clone the repo:
   ```bash
   git clone https://github.com/orue/homelab-containers.git
   cd homelab-containers
   ```
3. Copy and edit the environment file:
   ```bash
   cp .env.example ~/.config/containers/systemd/.env
   # Fill in passwords and set SERVER_1_IP / SERVER_2_IP to actual IPs
   # On Server 2, set POSTGRES_HOST, MONGO_HOST, OLLAMA_HOST to Server 1's IP
   ```

### Server 1 — Data / Compute

```bash
./scripts/install-postgresql.sh
./scripts/install-mongodb.sh
./scripts/install-ollama.sh
```

### Server 2 — Applications

```bash
./scripts/install-webserver.sh
./scripts/install-python.sh
./scripts/install-jupyterhub.sh
```

## Cross-Server Communication

Apps on Server 2 reach data services on Server 1 through **Server 1's LAN IP and published ports**.

> **Important:** `host.containers.internal` only resolves to the **same host**. For cross-server connections, use the remote server's LAN IP or the `POSTGRES_HOST` / `MONGO_HOST` / `OLLAMA_HOST` environment variables.

### Example: Python on Server 2 → PostgreSQL on Server 1

```python
import os

# Uses POSTGRES_HOST from .env (Server 1's LAN IP)
db_host = os.environ.get("POSTGRES_HOST", "host.containers.internal")
DATABASE_URL = f"postgresql://postgres:password@{db_host}:5432/mydb"
```

### Example: Python on Server 2 → MongoDB on Server 1

```python
import os

mongo_host = os.environ.get("MONGO_HOST", "host.containers.internal")
MONGO_URL = f"mongodb://admin:password@{mongo_host}:27017/"
```

### Example: Python on Server 2 → Ollama on Server 1

```python
import os

ollama_host = os.environ.get("OLLAMA_HOST", "host.containers.internal")
response = requests.post(
    f"http://{ollama_host}:11434/api/generate",
    json={"model": "llama3", "prompt": "Hello!"},
)
```

## Firewall Rules

Open the required ports on each server for LAN access.

### Server 1 (Data / Compute)

```bash
# Allow Server 2 (and LAN) to reach data services
sudo ufw allow from 10.0.0.0/24 to any port 5432 proto tcp   # PostgreSQL
sudo ufw allow from 10.0.0.0/24 to any port 5050 proto tcp   # pgAdmin
sudo ufw allow from 10.0.0.0/24 to any port 27017 proto tcp  # MongoDB
sudo ufw allow from 10.0.0.0/24 to any port 11434 proto tcp  # Ollama API
```

### Server 2 (Applications)

```bash
# Allow LAN access to app services
sudo ufw allow from 10.0.0.0/24 to any port 8080 proto tcp   # Nginx
sudo ufw allow from 10.0.0.0/24 to any port 8100 proto tcp   # Python Backend
sudo ufw allow from 10.0.0.0/24 to any port 8000 proto tcp   # JupyterHub
```

## Verification

### From Server 2 — check connectivity to Server 1

```bash
# Replace 10.0.0.x with Server 1's actual IP

# PostgreSQL
pg_isready -h 10.0.0.x -p 5432
# or
nc -zv 10.0.0.x 5432

# MongoDB
nc -zv 10.0.0.x 27017

# Ollama
curl http://10.0.0.x:11434/api/tags
```

### From your Mac — check both servers

```bash
# Server 1
curl http://10.0.0.x:5050    # pgAdmin
curl http://10.0.0.x:11434   # Ollama

# Server 2
curl http://10.0.0.x:8080    # Nginx
curl http://10.0.0.x:8100    # Python Backend
curl http://10.0.0.x:8000    # JupyterHub
```

## Service Reference

| Service | Server | IP | Port | Protocol |
|---------|--------|-----|------|----------|
| PostgreSQL | 1 | `10.0.0.x` | 5432 | TCP |
| pgAdmin | 1 | `10.0.0.x` | 5050 | HTTP |
| MongoDB | 1 | `10.0.0.x` | 27017 | TCP |
| Ollama API | 1 | `10.0.0.x` | 11434 | HTTP |
| Nginx | 2 | `10.0.0.x` | 8080 | HTTP |
| Python Backend | 2 | `10.0.0.x` | 8100 | HTTP |
| JupyterHub | 2 | `10.0.0.x` | 8000 | HTTP |

## Related Docs

- [LAN-ACCESS.md](LAN-ACCESS.md) — accessing services from your Mac
- [CONTAINER-NETWORKING.md](CONTAINER-NETWORKING.md) — intra-host and cross-host networking details
- [REMOTE-ACCESS.md](REMOTE-ACCESS.md) — SSH tunnels and VPN for remote access
- [PYTHON-BACKEND.md](PYTHON-BACKEND.md) — Python app cross-server connection examples
