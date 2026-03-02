# Remote Access from macOS

This guide covers connecting to your homelab services from a macOS workstation.

> **On the same LAN as your server?** You may not need tunnels at all — see [LAN-ACCESS.md](LAN-ACCESS.md) for direct access.
> For container-to-container communication, see [CONTAINER-NETWORKING.md](CONTAINER-NETWORKING.md).

## SSH Tunnel (Recommended)

SSH tunnels are the simplest and most secure way to access services. No firewall changes are needed on the server.

### Quick Tunnel Commands

Forward a single service port. Replace `10.0.0.x` with the actual server IP.

```bash
# Server 1 — Data / Compute
ssh -N -L 5432:localhost:5432 user@10.0.0.x    # PostgreSQL
ssh -N -L 5050:localhost:5050 user@10.0.0.x    # pgAdmin
ssh -N -L 27017:localhost:27017 user@10.0.0.x  # MongoDB
ssh -N -L 11434:localhost:11434 user@10.0.0.x  # Ollama

# Server 2 — Applications
ssh -N -L 8080:localhost:8080 user@10.0.0.x    # Nginx
ssh -N -L 8000:localhost:8000 user@10.0.0.x    # JupyterHub
ssh -N -L 8100:localhost:8100 user@10.0.0.x    # Python Backend
```

Then open `http://localhost:<port>` in your browser (or connect with your database client on the forwarded port).

### Forward Multiple Ports

```bash
# Server 1
ssh -N \
  -L 5432:localhost:5432 \
  -L 5050:localhost:5050 \
  -L 27017:localhost:27017 \
  -L 11434:localhost:11434 \
  user@10.0.0.x

# Server 2
ssh -N \
  -L 8080:localhost:8080 \
  -L 8000:localhost:8000 \
  -L 8100:localhost:8100 \
  user@10.0.0.x
```

### Persistent SSH Config

Add this to `~/.ssh/config` on your Mac. With two servers, create a host entry for each:

```
# Server 1 — Data / Compute (PostgreSQL, MongoDB, Ollama)
Host homelab1
    HostName 10.0.0.x
    User your-username
    # PostgreSQL
    LocalForward 5432 localhost:5432
    # pgAdmin
    LocalForward 5050 localhost:5050
    # MongoDB
    LocalForward 27017 localhost:27017
    # Ollama
    LocalForward 11434 localhost:11434
    # Keep connection alive
    ServerAliveInterval 60
    ServerAliveCountMax 3

# Server 2 — Applications (Web Server, Python, JupyterHub)
Host homelab2
    HostName 10.0.0.x
    User your-username
    # Nginx
    LocalForward 8080 localhost:8080
    # JupyterHub
    LocalForward 8000 localhost:8000
    # Python Backend
    LocalForward 8100 localhost:8100
    # Keep connection alive
    ServerAliveInterval 60
    ServerAliveCountMax 3
```

Replace `10.0.0.x` with each server's actual IP. Then connect with:
```bash
# Tunnel to both servers (run in separate terminals)
ssh -N homelab1
ssh -N homelab2
```

Or to get a shell and tunnels simultaneously:
```bash
ssh homelab1
ssh homelab2
```

## VPN-Based Access (Alternative)

For always-on access without maintaining SSH sessions, consider a VPN.

### Tailscale

[Tailscale](https://tailscale.com/) provides a zero-config WireGuard mesh VPN:

1. Install Tailscale on both the server and your Mac
2. Authenticate both devices to your Tailnet
3. Access services directly using the server's Tailscale IP (e.g., `http://100.x.y.z:8080`)

```bash
# On the server
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up

# On your Mac
brew install tailscale
```

### WireGuard

For a self-hosted VPN:

1. Install WireGuard on the server and Mac
2. Configure a point-to-point tunnel
3. Access services over the VPN subnet

This requires port forwarding on your router (UDP 51820) if accessing from outside your LAN.

## Service URLs

Once tunnels (or VPN) are active, access services at:

| Service | URL |
|---------|-----|
| pgAdmin | http://localhost:5050 |
| Nginx | http://localhost:8080 |
| JupyterHub | http://localhost:8000 |
| Ollama API | http://localhost:11434 |
| PostgreSQL | `psql -h localhost -p 5432 -U postgres` |
| MongoDB | `mongosh mongodb://localhost:27017` |
| Python Backend | http://localhost:8100 |
