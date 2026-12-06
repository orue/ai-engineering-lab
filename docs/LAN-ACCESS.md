# LAN Access from macOS

Access your AI-LAB services directly from a Mac on the same network — no SSH tunnels or VPN required.

> **Not on the same network?** See [REMOTE-ACCESS.md](REMOTE-ACCESS.md) for SSH tunnel and VPN options.

## When to Use Direct LAN Access

| Method | Best for |
|--------|----------|
| **Direct LAN** (this guide) | Mac and server on the same network, quick access without extra setup |
| **SSH tunnels** | Remote access, or when you don't want to open firewall ports |
| **VPN (Tailscale/WireGuard)** | Always-on remote access across networks |

Direct LAN access is the simplest option when your Mac and server share the same subnet. No tunnels to maintain, no VPN client to run.

## Find Your Server's IP

### From the server

```bash
ip addr show | grep 'inet '
# Look for the address on your LAN interface (e.g., 10.0.0.x)
```

Or more specifically:

```bash
hostname -I | awk '{print $1}'
```

### From your router

Check your router's DHCP leases page (usually at `10.0.0.1` or `192.168.0.1`). Look for the server's hostname.

### Set a static IP (recommended)

To prevent the server's IP from changing, configure a static lease in your router's DHCP settings, or set a static IP on the server in `/etc/netplan/`:

```yaml
# /etc/netplan/01-static.yaml
network:
  version: 2
  ethernets:
    enp0s3:          # your interface name
      dhcp4: false
      addresses:
        - 10.0.0.x/24
      routes:
        - to: default
          via: 10.0.0.1
      nameservers:
        addresses: [1.1.1.1, 8.8.8.8]
```

Apply with:

```bash
sudo netplan apply
```

## Firewall Setup

By default, rootless Podman publishes ports on all interfaces — but UFW may block incoming connections. Open the service ports for your LAN only:

```bash
# Allow from your local subnet only (adjust the subnet to match yours)
sudo ufw allow from 10.0.0.0/24 to any port 8978 proto tcp   # CloudBeaver
sudo ufw allow from 10.0.0.0/24 to any port 8090 proto tcp   # Dashboard
sudo ufw allow from 10.0.0.0/24 to any port 8443 proto tcp   # Caddy Proxy (HTTPS)
sudo ufw allow from 10.0.0.0/24 to any port 3000 proto tcp   # Grafana
sudo ufw allow from 10.0.0.0/24 to any port 9090 proto tcp   # Prometheus
```

For database ports, consider whether you really need them open on the LAN:

```bash
# Only if you need direct database access from your Mac
sudo ufw allow from 10.0.0.0/24 to any port 5432 proto tcp   # PostgreSQL
```

Verify with:

```bash
sudo ufw status numbered
```

> **Tip:** The `scripts/ufw-setup.sh` helper can configure these rules interactively.

## Service URLs

Replace `your-server-ip` with each server's actual IP. If using multiple servers, see [MULTI-SERVER.md](MULTI-SERVER.md) for setup.

| Service | URL |
|---------|-----|
| CloudBeaver | http://your-server-ip:8978 |
| Dashboard | http://your-server-ip:8090 |
| Grafana | http://your-server-ip:3000 |
| Prometheus | http://your-server-ip:9090 |
| PostgreSQL | `psql -h your-server-ip -p 5432 -U postgres` |

## macOS Tips

### Use a hostname instead of an IP

Install Avahi on the server so your Mac can resolve it via mDNS (Bonjour):

```bash
sudo apt install avahi-daemon
sudo systemctl enable --now avahi-daemon
```

By default, Avahi advertises the server's hostname with a `.local` suffix. If your server's hostname is `ai-engineering-lab`, you can access services at:

```
http://ai-engineering-lab.local:8090
http://ai-engineering-lab.local:8978
```

Check or set the server hostname:

```bash
hostnamectl hostname             # view
sudo hostnamectl hostname ai-engineering-lab  # set
```

macOS supports mDNS natively — no extra software needed on the Mac side.

### Browser bookmarks

Save your most-used service URLs as bookmarks or a bookmark folder for quick access.

### Test connectivity

From your Mac terminal:

```bash
# Ping the server
ping 10.0.0.x

# Check if a port is open
nc -zv 10.0.0.x 8090

# Or using curl
curl http://10.0.0.x:8090
```

## Security Considerations

**LAN-only firewall rules are preferable to opening ports to all interfaces.** The `ufw allow from 10.0.0.0/24` rules above restrict access to devices on your local network, which is a reasonable trust boundary for a private lab server.

However, keep in mind:

- **Any device on your LAN can reach these ports** — this includes IoT devices, guests on your Wi-Fi, etc.
- **The database port (5432) carries more risk** — if exposed, ensure you have strong passwords. Consider accessing databases through CloudBeaver or your application rather than opening them directly.
- **SSH tunnels are still better when:**
  - You're on an untrusted or shared network
  - You want zero open ports on the server
  - You need to access the server from outside your LAN

For inter-container communication patterns, see [CONTAINER-NETWORKING.md](CONTAINER-NETWORKING.md).
