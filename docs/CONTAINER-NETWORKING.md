# Container Networking

How containers communicate with each other — within a stack, across stacks, and across servers.

## Same Server

### Intra-Stack (Same Docker Network)

Containers in the same stack share a Docker network and can reach each other by **container name** as a hostname. No published ports are needed for internal communication.

For example, in the PostgreSQL stack both containers are on the `ailab-postgres` network:

```
ailab-pgadmin → ailab-postgres:5432    (container name, internal port)
```

This is the stack's `default` network in its `compose.yaml`. Containers on the same network get automatic DNS resolution for sibling container names.

**Example compose excerpt:**

```yaml
services:
  ailab-postgres:
    container_name: ailab-postgres
    ports: ["5432:5432"]
    networks: [default, lab]
  ailab-pgadmin:
    container_name: ailab-pgadmin
    ports: ["5050:80"]
    networks: [default, lab]

networks:
  default:
    name: ailab-postgres
  lab:
    name: ailab-net
    external: true
```

Both containers are on `ailab-postgres`, so pgAdmin connects to Postgres at `ailab-postgres:5432`, with no host networking involved.

### Cross-Stack (the Shared Network)

Every stack service that another stack calls also joins the `ailab-net` network, so they reach each other by **container name** and the container's own port:

```
ailab-litellm → ailab-postgres:5432
ailab-jupyter → ailab-litellm:4000
```

The installers write these addresses (`lab_endpoint` in `scripts/lib-ai-engineering-lab.sh`). The network belongs to no stack: removing a stack keeps it, and **Uninstall / Reset** removes it.

### Your Own App Containers

Join the shared network to reach a lab service by name:

```yaml
networks:
  default:
    name: ailab-net
    external: true
```

```ini
DATABASE_URL=postgresql://postgres:password@ailab-postgres:5432/mydb
```

You can also use the host's published ports through `host.containers.internal` (add `--add-host=host.containers.internal:host-gateway`). That only works while the port is published on an address the container can reach.

## Cross-Server

If you spread stacks across multiple servers, containers on one host reach services on another through **LAN IP and published ports**. There is no automatic container DNS across hosts.

For the full deployment guide, see [MULTI-SERVER.md](MULTI-SERVER.md). Run `./ai-engineering-lab.sh --setup` to configure your server layout.

### Server-to-Server Communication

> **Important:** `host.containers.internal` only resolves to the **same host**. For cross-server connections, you must use the remote server's LAN IP.

```
server-a (my-app) → 10.0.0.x:5432 → server-b (ailab-postgres)
```

**Example:** an app container connecting to PostgreSQL on a different server, using `POSTGRES_HOST` (set to the remote server's IP in `.env` by the setup wizard):

```yaml
# my-app compose.yaml
services:
  my-app:
    env_file: .env
    # Docker doesn't provide host.containers.internal; map it to the host
    # for the single-server fallback:
    extra_hosts:
      - "host.containers.internal:host-gateway"
    # The app builds its URL from POSTGRES_HOST, falling back to
    # host.containers.internal when it isn't set (single server):
    #   postgresql://postgres:password@${POSTGRES_HOST}:5432/mydb
```

This requires:
- The remote server's firewall allows the connection (see [LAN-ACCESS.md](LAN-ACCESS.md#firewall-setup))
- The target service publishes the port on all interfaces (the default for a compose `ports:` entry, unless the publish address was narrowed with **Network access**)
- Both servers are on the same network (or routable to each other)

### Network Considerations

- **No cross-host container DNS** — container name resolution only works within a single host. You must use IPs or hostnames (e.g., via Avahi/mDNS) to address other servers.
- **`host.containers.internal` is same-host only** — the compose files map this name to the container's host machine with `host-gateway`; it never reaches remote servers. Cross-server connections must use LAN IPs or env vars like `POSTGRES_HOST`.
- **Rootless networking** — rootless Docker uses `rootlesskit` for networking, which operates in user space. This adds slight overhead but requires no root privileges.
- **Port conflicts** — if both servers run the same stack, ensure ports don't conflict on the client side when accessing them.

### Overlay Options for Multi-Site Setups

If your servers are on different networks (e.g., different physical locations), you need a network overlay:

- **Tailscale** — zero-config WireGuard mesh. Install on both servers and use Tailscale IPs (`100.x.y.z`). See [REMOTE-ACCESS.md](REMOTE-ACCESS.md#tailscale).
- **WireGuard** — self-hosted VPN tunnel between sites. More setup, full control.

With either option, containers connect to the remote server's overlay IP just like a LAN IP:

```ini
# Using Tailscale IP for a remote PostgreSQL server
DATABASE_URL=postgresql://postgres:password@100.64.0.2:5432/mydb
```

## Connection Method Reference

| Scenario | Method | Address format | Notes |
|----------|--------|---------------|-------|
| Same stack | Container name | `containername:port` | Automatic DNS on shared network |
| Different stack, same host | Container name | `containername:port` | Over the `ailab-net` network |
| Different host, same LAN | LAN IP | `10.0.0.x:published_port` | Open firewall if needed |
| Different host, different network | Overlay IP | `100.x.y.z:published_port` | Requires Tailscale/WireGuard |
| From Mac on LAN | Server LAN IP | `10.0.0.x:published_port` | See [LAN-ACCESS.md](LAN-ACCESS.md) |
| From Mac remotely | SSH tunnel / VPN | `localhost:port` or overlay IP | See [REMOTE-ACCESS.md](REMOTE-ACCESS.md) |
