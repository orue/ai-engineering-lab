# Container Networking

How containers communicate with each other — within a stack, across stacks, and across servers.

## Same Server

### Intra-Stack (Same Podman Network)

Containers in the same stack share a Podman network and can reach each other by **container name** as a hostname. No published ports are needed for internal communication.

For example, in the PostgreSQL stack both `postgres` and `pgadmin` are on the `postgresql` network:

```
pgadmin → postgresql:5432    (container name, internal port)
```

This is defined by the `Network=` line in each container's quadlet file. Containers on the same network get automatic DNS resolution for sibling container names.

**Example quadlet excerpt:**

```ini
# postgresql.container
[Container]
ContainerName=postgresql
Network=postgresql.network
PublishPort=5432:5432

# pgadmin.container
[Container]
ContainerName=pgadmin
Network=postgresql.network
PublishPort=5050:80
```

Both containers are on `postgresql.network`, so pgAdmin connects to Postgres at `postgresql:5432` — no host networking involved.

### Cross-Stack (Different Podman Networks)

Containers on **different** networks cannot reach each other directly. Instead, they connect through the host's published ports using the special hostname `host.containers.internal`.

```
python container → host.containers.internal:5432 → host → postgres container
```

This is the pattern used in the [Python Backend guide](PYTHON-BACKEND.md#connecting-to-other-stacks):

```python
# Python app connecting to PostgreSQL (different stack)
DATABASE_URL = "postgresql://postgres:password@host.containers.internal:5432/mydb"

# Python app connecting to MongoDB (different stack)
MONGO_URL = "mongodb://admin:password@host.containers.internal:27017/"

# Python app connecting to Ollama (different stack)
OLLAMA_URL = "http://host.containers.internal:11434/api/generate"
```

**Trade-offs:**
- Simple — no extra network configuration needed
- Traffic routes through the host's network stack
- Requires the target service to have a published port

### Shared Networks (Direct Cross-Stack Communication)

For higher performance or when you don't want to publish a port, you can attach a container to a second network. Add another `Network=` line in the container's quadlet file.

**Example:** Connect the Python backend directly to the PostgreSQL network:

```ini
# python.container
[Container]
ContainerName=python
Network=python.network
Network=postgresql.network
PublishPort=8100:8000
```

After reloading (`systemctl --user daemon-reload && systemctl --user restart python.service`), the Python container can reach Postgres by container name:

```python
# Direct connection — no host routing
DATABASE_URL = "postgresql://postgres:password@postgresql:5432/mydb"
```

**When to use shared networks:**
- You need lower latency between specific containers
- You don't want to expose a service port on the host
- You want direct container-to-container DNS resolution across stacks

**Caveat:** Shared networks increase coupling between stacks. If you restart the PostgreSQL network, it may affect the Python container too.

## Cross-Server (Two-Server Layout)

The default deployment uses two servers on the `10.0.0.0/24` network:

- **Server 1** (`10.0.0.x`): PostgreSQL, MongoDB, Ollama (data/compute)
- **Server 2** (`10.0.0.x`): Web Server, Python Backend, JupyterHub (apps)

For the full deployment guide, see [MULTI-SERVER.md](MULTI-SERVER.md).

### Server-to-Server Communication

Containers on Server 2 reach services on Server 1 through **Server 1's LAN IP and published ports**. There is no automatic container DNS across hosts.

> **Important:** `host.containers.internal` only resolves to the **same host**. For cross-server connections, you must use the remote server's LAN IP.

```
Server 2 (python) → 10.0.0.x:5432 → Server 1 (postgres)
```

**Example:** Python backend on Server 2 connecting to PostgreSQL on Server 1:

```python
import os

# Use POSTGRES_HOST env var (set to Server 1's IP in .env)
db_host = os.environ.get("POSTGRES_HOST", "host.containers.internal")
DATABASE_URL = f"postgresql://postgres:password@{db_host}:5432/mydb"
```

This requires:
- Server 1's firewall allows the connection (see [LAN-ACCESS.md](LAN-ACCESS.md#firewall-setup))
- The target service publishes the port on all interfaces (the default for Podman's `PublishPort`)
- Both servers are on the same network (or routable to each other)

### Podman Network Considerations

- **No cross-host container DNS** — Podman's container name resolution only works within a single host. You must use IPs or hostnames (e.g., via Avahi/mDNS) to address other servers.
- **`host.containers.internal` is same-host only** — this special hostname resolves to the container's host machine, not remote servers. Cross-server connections must use LAN IPs or env vars like `POSTGRES_HOST`.
- **Rootless networking** — rootless Podman uses `slirp4netns` or `pasta` for networking, which operates in user space. This adds slight overhead but requires no root privileges.
- **Port conflicts** — if both servers run the same stack, ensure ports don't conflict on the client side when accessing them.

### Overlay Options for Multi-Site Setups

If your servers are on different networks (e.g., different physical locations), you need a network overlay:

- **Tailscale** — zero-config WireGuard mesh. Install on both servers and use Tailscale IPs (`100.x.y.z`). See [REMOTE-ACCESS.md](REMOTE-ACCESS.md#tailscale).
- **WireGuard** — self-hosted VPN tunnel between sites. More setup, full control.

With either option, containers connect to the remote server's overlay IP just like a LAN IP:

```python
# Using Tailscale IP for a remote PostgreSQL server
DATABASE_URL = "postgresql://postgres:password@100.64.0.2:5432/mydb"
```

## Connection Method Reference

| Scenario | Method | Address format | Notes |
|----------|--------|---------------|-------|
| Same stack | Container name | `containername:port` | Automatic DNS on shared network |
| Different stack, same host | `host.containers.internal` | `host.containers.internal:published_port` | Routes through host |
| Different stack, shared network | Container name | `containername:port` | Add extra `Network=` line in quadlet |
| Different host, same LAN | LAN IP | `10.0.0.x:published_port` | Open firewall if needed |
| Different host, different network | Overlay IP | `100.x.y.z:published_port` | Requires Tailscale/WireGuard |
| From Mac on LAN | Server LAN IP | `10.0.0.x:published_port` | See [LAN-ACCESS.md](LAN-ACCESS.md) |
| From Mac remotely | SSH tunnel / VPN | `localhost:port` or overlay IP | See [REMOTE-ACCESS.md](REMOTE-ACCESS.md) |
