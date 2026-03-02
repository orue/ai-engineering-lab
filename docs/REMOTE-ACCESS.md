# Remote Access from macOS

This guide covers connecting to your homelab services from a macOS workstation.

> **On the same LAN as your server?** You may not need tunnels at all — see [LAN-ACCESS.md](LAN-ACCESS.md) for direct access.
> For container-to-container communication, see [CONTAINER-NETWORKING.md](CONTAINER-NETWORKING.md).

## SSH Tunnel (Recommended)

SSH tunnels are the simplest and most secure way to access services. No firewall changes are needed on the server.

### Quick Tunnel Commands

Forward a single service port:

```bash
# PostgreSQL
ssh -N -L 5432:localhost:5432 user@homelab

# pgAdmin
ssh -N -L 5050:localhost:5050 user@homelab

# Web Server (Nginx)
ssh -N -L 8080:localhost:8080 user@homelab

# MongoDB
ssh -N -L 27017:localhost:27017 user@homelab

# Ollama
ssh -N -L 11434:localhost:11434 user@homelab

# JupyterHub
ssh -N -L 8000:localhost:8000 user@homelab

# Python Backend
ssh -N -L 8100:localhost:8100 user@homelab
```

Then open `http://localhost:<port>` in your browser (or connect with your database client on the forwarded port).

### Forward Multiple Ports

```bash
ssh -N \
  -L 5432:localhost:5432 \
  -L 5050:localhost:5050 \
  -L 8080:localhost:8080 \
  -L 27017:localhost:27017 \
  -L 11434:localhost:11434 \
  -L 8000:localhost:8000 \
  -L 8100:localhost:8100 \
  user@homelab
```

### Persistent SSH Config

Add this to `~/.ssh/config` on your Mac:

```
Host homelab
    HostName 192.168.1.100
    User your-username
    # PostgreSQL
    LocalForward 5432 localhost:5432
    # pgAdmin
    LocalForward 5050 localhost:5050
    # Nginx
    LocalForward 8080 localhost:8080
    # MongoDB
    LocalForward 27017 localhost:27017
    # Ollama
    LocalForward 11434 localhost:11434
    # JupyterHub
    LocalForward 8000 localhost:8000
    # Python Backend
    LocalForward 8100 localhost:8100
    # Keep connection alive
    ServerAliveInterval 60
    ServerAliveCountMax 3
```

Then connect with:
```bash
ssh -N homelab
```

Or to get a shell and tunnels simultaneously:
```bash
ssh homelab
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
