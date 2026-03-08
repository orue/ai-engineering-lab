# Remote Access from macOS

This guide covers connecting to your homelab services from a macOS workstation.

> **On the same LAN as your server?** You may not need tunnels at all — see [LAN-ACCESS.md](LAN-ACCESS.md) for direct access.
> For container-to-container communication, see [CONTAINER-NETWORKING.md](CONTAINER-NETWORKING.md).

## SSH Tunnel (Recommended)

SSH tunnels are the simplest and most secure way to access services. No firewall changes are needed on the server.

### Quick Tunnel Commands

Forward a single service port. Replace `your-server-ip` with the actual server IP.

```bash
ssh -N -L 5432:localhost:5432 user@your-server-ip    # PostgreSQL
ssh -N -L 5050:localhost:5050 user@your-server-ip    # pgAdmin
ssh -N -L 27017:localhost:27017 user@your-server-ip  # MongoDB
ssh -N -L 11434:localhost:11434 user@your-server-ip  # Ollama
ssh -N -L 8080:localhost:8080 user@your-server-ip    # Caddy
ssh -N -L 8000:localhost:8000 user@your-server-ip    # JupyterHub
ssh -N -L 8100:localhost:8100 user@your-server-ip    # Python Backend
```

Then open `http://localhost:<port>` in your browser (or connect with your database client on the forwarded port).

### Forward Multiple Ports

Forward all ports for a server in one command:

```bash
ssh -N \
  -L 5432:localhost:5432 \
  -L 5050:localhost:5050 \
  -L 27017:localhost:27017 \
  -L 11434:localhost:11434 \
  -L 8080:localhost:8080 \
  -L 8000:localhost:8000 \
  -L 8100:localhost:8100 \
  user@your-server-ip
```

Only include the `-L` lines for ports that server actually hosts.

### Persistent SSH Config

Add a host entry to `~/.ssh/config` on your Mac for each server. Include only the `LocalForward` lines for services that server hosts:

```
Host homelab
    HostName your-server-ip
    User your-username
    # Add LocalForward lines for each service on this server:
    LocalForward 5432 localhost:5432    # PostgreSQL
    LocalForward 5050 localhost:5050    # pgAdmin
    LocalForward 27017 localhost:27017  # MongoDB
    LocalForward 11434 localhost:11434  # Ollama
    LocalForward 8080 localhost:8080    # Caddy
    LocalForward 8000 localhost:8000    # JupyterHub
    LocalForward 8100 localhost:8100    # Python Backend
    # Keep connection alive
    ServerAliveInterval 60
    ServerAliveCountMax 3
```

For multi-server setups, add one `Host` entry per server (e.g., `homelab1`, `homelab2`) with only the ports that server hosts.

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
| Web Server | http://localhost:8080 |
| JupyterHub | http://localhost:8000 |
| Ollama API | http://localhost:11434 |
| PostgreSQL | `psql -h localhost -p 5432 -U postgres` |
| MongoDB | `mongosh mongodb://localhost:27017` |
| Python Backend | http://localhost:8100 |
| Dashboard | http://localhost:8090 |
