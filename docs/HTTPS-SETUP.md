# HTTPS/TLS Setup

The Caddy TLS Reverse Proxy stack provides HTTPS access to all AI-LAB services through a single port (8443) using Caddy's built-in internal CA. Each service gets its own subdomain with automatic TLS certificates.

## How It Works

Caddy acts as a central reverse proxy that terminates TLS and forwards requests to the backend services:

```text
Browser                    Caddy Proxy (:8443)              Backend Services
  |                              |                                |
  |  https://cloudbeaver.ai-engineering-lab.local:8443                           |
  |----------------------------->|  reverse_proxy localhost:8978   |
  |                              |------------------------------->|
  |                              |                                |
  |  https://grafana.ai-engineering-lab.local:8443                           |
  |----------------------------->|  reverse_proxy localhost:3000   |
  |                              |------------------------------->|
```

Caddy uses its **internal CA** to generate TLS certificates automatically — no public domain or internet access required. This is ideal for LAN-only use.

## Installation

1. Add the domain to your `.env` file (optional — defaults to `ai-engineering-lab.local`):

   ```bash
   echo "PROXY_DOMAIN=ai-engineering-lab.local" >> ~/.config/containers/systemd/.env
   ```

2. Install from the interactive menu or directly:

   ```bash
   ./ai-engineering-lab.sh    # Choose "Caddy Proxy (TLS)"
   # or
   ./scripts/install-caddy-proxy.sh
   ```

## DNS Setup

Each service uses a subdomain. You need DNS entries pointing all subdomains to your server's IP.

### Option A: `/etc/hosts` (simplest)

Add entries to `/etc/hosts` on each client machine (Mac, Linux, Windows):

```bash
# Replace 10.0.0.10 with your server's actual IP
10.0.0.10  cloudbeaver.ai-engineering-lab.local
10.0.0.10  dashboard.ai-engineering-lab.local
10.0.0.10  grafana.ai-engineering-lab.local
10.0.0.10  prometheus.ai-engineering-lab.local
```

On macOS/Linux, edit with:

```bash
sudo nano /etc/hosts
```

On Windows, edit `C:\Windows\System32\drivers\etc\hosts` as Administrator.

### Option B: Local DNS (Pi-hole, dnsmasq, Unbound)

If you run a local DNS server, add a wildcard record:

```
# dnsmasq example
address=/ai-engineering-lab.local/10.0.0.10

# Pi-hole: add to /etc/dnsmasq.d/02-ai-engineering-lab.conf
address=/ai-engineering-lab.local/10.0.0.10
```

This routes all `*.ai-engineering-lab.local` subdomains to your server automatically.

## Trusting the CA Certificate

Caddy's internal CA generates a root certificate that clients need to trust to avoid browser warnings.

### Extract the CA certificate

The CA cert is stored in Caddy's data volume. Extract it from the running container:

```bash
podman exec caddy-proxy cat /data/caddy/pki/authorities/local/root.crt > ~/caddy-root-ca.crt
```

### macOS

```bash
# Copy the cert to your Mac (via scp, shared folder, etc.)
scp user@your-server-ip:~/caddy-root-ca.crt ~/Desktop/

# Add to the system keychain
sudo security add-trusted-cert -d -r trustRoot \
    -k /Library/Keychains/System.keychain \
    ~/Desktop/caddy-root-ca.crt
```

Or double-click the `.crt` file, add it in Keychain Access, and set it to "Always Trust".

### Linux (Ubuntu/Debian)

```bash
sudo cp caddy-root-ca.crt /usr/local/share/ca-certificates/caddy-root-ca.crt
sudo update-ca-certificates
```

### Windows

```powershell
# Run PowerShell as Administrator
Import-Certificate -FilePath .\caddy-root-ca.crt -CertStoreLocation Cert:\LocalMachine\Root
```

### Firefox

Firefox uses its own certificate store. Go to **Settings > Privacy & Security > Certificates > View Certificates > Authorities > Import** and select the `.crt` file.

## Service URLs

Once DNS and CA trust are configured:

| Service | URL |
|---------|-----|
| CloudBeaver | https://cloudbeaver.ai-engineering-lab.local:8443 |
| Dashboard | https://dashboard.ai-engineering-lab.local:8443 |
| Grafana | https://grafana.ai-engineering-lab.local:8443 |
| Prometheus | https://prometheus.ai-engineering-lab.local:8443 |

## Using Port 443 (Optional)

By default the proxy listens on port 8443 because rootless Podman cannot bind to ports below 1024. To use the standard HTTPS port 443:

```bash
# Allow unprivileged users to bind to ports >= 80
sudo sysctl -w net.ipv4.ip_unprivileged_port_start=80
# Make it permanent
echo "net.ipv4.ip_unprivileged_port_start=80" | sudo tee /etc/sysctl.d/50-unprivileged-ports.conf
```

Then update the quadlet to publish on 443:

```bash
# Edit the container quadlet
# Change: PublishPort=8443:443
# To:     PublishPort=443:443
vim ~/.config/containers/systemd/caddy-proxy.container
systemctl --user daemon-reload
systemctl --user restart caddy-proxy.service
```

Also open the port in the firewall:

```bash
sudo ufw allow 443/tcp comment "ai-engineering-lab: caddy-proxy"
```

## Multi-Server Deployments

In a multi-server setup, the proxy resolves backend hosts using the IPs from your server configuration. The install script automatically substitutes the correct host for each service based on your `.ai-engineering-lab.conf`.

Run the installer on the server where you want the proxy to live. It will detect your multi-server config and route to remote services over the LAN.

## Firewall

Open the proxy port:

```bash
sudo ufw allow from 10.0.0.0/24 to any port 8443 proto tcp  # Caddy TLS Proxy
```

Or use the interactive firewall manager:

```bash
./scripts/ufw-setup.sh
```

## Future: Let's Encrypt

The current setup uses Caddy's internal CA, which is perfect for LAN-only access. For public-facing services with real TLS certificates from Let's Encrypt, the following changes are needed:

### Prerequisites

- A **public domain name** (e.g., `ai-engineering-lab.example.com`) with DNS records pointing to your server's public IP
- **Port 80 and 443** accessible from the internet (router port forwarding)
- Or use Caddy's **DNS challenge** with a supported DNS provider (Cloudflare, Route53, etc.) to avoid opening ports

### Implementation Plan

1. **Caddyfile changes** — replace `local_certs` with real domain names and remove `auto_https disable_redirects`:

   ```
   {
       # Remove local_certs — Caddy will use Let's Encrypt by default
       email you@example.com
   }

   cloudbeaver.ai-engineering-lab.example.com {
       reverse_proxy host.containers.internal:8978
   }
   ```

2. **DNS challenge (no open ports)** — if you don't want to expose ports 80/443, use the DNS challenge with a Caddy DNS plugin:

   ```
   {
       email you@example.com
   }

   cloudbeaver.ai-engineering-lab.example.com {
       tls {
           dns cloudflare {env.CF_API_TOKEN}
       }
       reverse_proxy host.containers.internal:8978
   }
   ```

   This requires building a custom Caddy image with the DNS provider plugin.

3. **Wildcard certificate** — use a single wildcard cert for all subdomains:

   ```
   *.ai-engineering-lab.example.com {
       tls {
           dns cloudflare {env.CF_API_TOKEN}
       }

       @cloudbeaver host cloudbeaver.ai-engineering-lab.example.com
       handle @cloudbeaver {
           reverse_proxy host.containers.internal:8978
       }

       @grafana host grafana.ai-engineering-lab.example.com
       handle @grafana {
           reverse_proxy host.containers.internal:3000
       }

       # ... other services
   }
   ```

4. **Environment variables** — add DNS provider credentials to `.env`:

   ```
   CF_API_TOKEN=your-cloudflare-api-token
   ```

5. **Custom Caddy image** — create a `Dockerfile` that builds Caddy with the DNS provider module:

   ```dockerfile
   FROM docker.io/library/caddy:2.11.2-builder AS builder
   RUN xcaddy build --with github.com/caddy-dns/cloudflare

   FROM docker.io/library/caddy:2.11.2-alpine
   COPY --from=builder /usr/bin/caddy /usr/bin/caddy
   ```

No client-side CA trust is needed with Let's Encrypt — browsers trust it natively.
