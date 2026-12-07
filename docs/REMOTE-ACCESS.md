# Remote Access from macOS

This guide covers connecting to your AI-LAB services from a macOS workstation.

> **On the same LAN as your server?** You may not need tunnels at all — see [LAN-ACCESS.md](LAN-ACCESS.md) for direct access.
> For container-to-container communication, see [CONTAINER-NETWORKING.md](CONTAINER-NETWORKING.md).

## SSH Tunnel (Recommended)

SSH tunnels are the simplest and most secure way to access services. No firewall changes are needed on the server.

### Quick Tunnel Commands

Forward a single service port. Replace `your-server-ip` with the actual server IP.

```bash
ssh -N -L 5432:localhost:5432 user@your-server-ip    # PostgreSQL
ssh -N -L 8978:localhost:8978 user@your-server-ip    # CloudBeaver
ssh -N -L 8090:localhost:8090 user@your-server-ip    # Dashboard
ssh -N -L 3000:localhost:3000 user@your-server-ip    # Grafana
ssh -N -L 9090:localhost:9090 user@your-server-ip    # Prometheus
```

Then open `http://localhost:<port>` in your browser (or connect with your database client on the forwarded port).

### Forward Multiple Ports

Forward all ports for a server in one command:

```bash
ssh -N \
  -L 5432:localhost:5432 \
  -L 8978:localhost:8978 \
  -L 8090:localhost:8090 \
  -L 3000:localhost:3000 \
  -L 9090:localhost:9090 \
  user@your-server-ip
```

Only include the `-L` lines for ports that server actually hosts.

### Persistent SSH Config

Add a host entry to `~/.ssh/config` on your Mac for each server. Include only the `LocalForward` lines for services that server hosts:

```
Host ai-engineering-lab
    HostName your-server-ip
    User your-username
    # Add LocalForward lines for each service on this server:
    LocalForward 5432 localhost:5432    # PostgreSQL
    LocalForward 8978 localhost:8978    # CloudBeaver
    LocalForward 8090 localhost:8090    # Dashboard
    LocalForward 3000 localhost:3000    # Grafana
    LocalForward 9090 localhost:9090    # Prometheus
    # Keep connection alive
    ServerAliveInterval 60
    ServerAliveCountMax 3
```

For multi-server setups, add one `Host` entry per server (e.g., `ai-engineering-lab1`, `ai-engineering-lab2`) with only the ports that server hosts.

Then connect with:
```bash
ssh -N ai-engineering-lab
```

Or to get a shell and tunnels simultaneously:
```bash
ssh ai-engineering-lab
```

## VPN-Based Access (Alternative)

For always-on access without maintaining SSH sessions, consider a VPN.

### Tailscale

[Tailscale](https://tailscale.com/) provides a zero-config WireGuard mesh VPN:

1. Install Tailscale on both the server and your Mac
2. Authenticate both devices to your Tailnet
3. Access services directly using the server's Tailscale IP (e.g., `http://100.x.y.z:8090`)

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
| CloudBeaver | http://localhost:8978 |
| PostgreSQL | `psql -h localhost -p 5432 -U postgres` |
| Dashboard | http://localhost:8090 |
| Grafana | http://localhost:3000 |
| Prometheus | http://localhost:9090 |
