# Multi-Server Deployment

This guide covers deploying AI-LAB containers across multiple servers on your LAN.

> **Single-server setup?** You can run everything on one machine — just run `./ai-engineering-lab.sh`. Without a server configuration it assumes a single server.

## Setup

The easiest way to configure a multi-server deployment is through the setup wizard:

```bash
./ai-engineering-lab.sh --setup
```

The wizard will ask you to:
1. Choose multi-server mode
2. Define your servers (name and IP for each)
3. Assign stacks to each server (any stack can go on any server)
4. Identify which server you're currently on

It saves the config to `~/.config/containers/systemd/.ai-engineering-lab.conf` and updates your `.env` with cross-server host variables. Run it again any time to reconfigure.

## Per-Server Install Steps

### All servers

1. Install Podman — follow [INSTALL-PODMAN.md](INSTALL-PODMAN.md)
2. Clone the repo:
   ```bash
   git clone https://github.com/orue/ai-engineering-lab.git
   cd ai-engineering-lab
   ```
3. Copy and edit the environment file:
   ```bash
   cp .env.example ~/.config/containers/systemd/.env
   # Fill in passwords
   ```
4. Run the setup wizard:
   ```bash
   ./ai-engineering-lab.sh --setup
   ```
5. Install stacks — the installer shows which stacks belong to this server:
   ```bash
   ./ai-engineering-lab.sh
   # "Install all stacks for this server" only installs stacks assigned to this server
   ```

Repeat on each server, selecting the correct "this machine" during setup.

## Cross-Server Communication

Apps on one server reach services on another through **LAN IP and published ports**. The setup wizard sets `POSTGRES_HOST` in your `.env` automatically, and the Dashboard and Caddy Proxy are configured with the right server for each stack when you install them.

> **Important:** `host.containers.internal` only resolves to the **same host**. For cross-server connections, use the remote server's LAN IP or the environment variables from `.env`.

### Example: your app → PostgreSQL (different server)

An app container of your own that reads the lab's `.env` (`EnvironmentFile=%h/.config/containers/systemd/.env`) gets `POSTGRES_HOST` and can build its connection string from it, falling back to `host.containers.internal` on a single server:

```text
postgresql://postgres:password@${POSTGRES_HOST}:5432/mydb
```

## Firewall Rules

Open the required ports on each server for LAN access. Only open ports for the stacks that server hosts:

```bash
# Database stack
sudo ufw allow from 10.0.0.0/24 to any port 5432 proto tcp   # PostgreSQL
sudo ufw allow from 10.0.0.0/24 to any port 5050 proto tcp   # pgAdmin

# Web and monitoring stacks
sudo ufw allow from 10.0.0.0/24 to any port 8090 proto tcp   # Dashboard
sudo ufw allow from 10.0.0.0/24 to any port 8443 proto tcp   # Caddy Proxy (HTTPS)
sudo ufw allow from 10.0.0.0/24 to any port 3000 proto tcp   # Grafana
sudo ufw allow from 10.0.0.0/24 to any port 9090 proto tcp   # Prometheus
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

# Prometheus
curl http://your-server-ip:9090/-/healthy
```

### From your Mac — check any server

```bash
curl http://your-server-ip:5050    # pgAdmin
curl http://your-server-ip:8090    # Dashboard
curl http://your-server-ip:3000    # Grafana
curl http://your-server-ip:9090    # Prometheus
```

## Service Reference

| Service | Port | Protocol |
|---------|------|----------|
| PostgreSQL | 5432 | TCP |
| pgAdmin | 5050 | HTTP |
| Dashboard | 8090 | HTTP |
| Caddy Proxy | 8443 | HTTPS |
| Grafana | 3000 | HTTP |
| Prometheus | 9090 | HTTP |

## Related Docs

- [LAN-ACCESS.md](LAN-ACCESS.md) — accessing services from your Mac
- [CONTAINER-NETWORKING.md](CONTAINER-NETWORKING.md) — intra-host and cross-host networking details
- [REMOTE-ACCESS.md](REMOTE-ACCESS.md) — SSH tunnels and VPN for remote access
