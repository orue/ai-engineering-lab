# Accessing the lab from your computer

**For:** everyone. Learners: start with [Pick a way in](#pick-a-way-in). Engineers and production readers: read [Publish address](#publish-address) and [Firewalls](#firewalls).

The lab runs on a server. You use it from your own computer with a browser, a database client or an S3 client. This page covers how to reach it and what goes wrong.

## Pick a way in

| Way | Use it when | Setup |
|---|---|---|
| **Direct on your LAN** | The server is at home or in an office, on the same network | Use the server's IP address. See [LAN access](../LAN-ACCESS.md) |
| **SSH tunnel** | The server is in the cloud, or ports are limited to `127.0.0.1` | One `ssh -L` command. See [Remote access](../REMOTE-ACCESS.md) |
| **VPN** (Tailscale, WireGuard) | You want it always on, from anywhere | See [Remote access](../REMOTE-ACCESS.md) |

If you do not know which, use an SSH tunnel. It works in every case and needs no firewall change.

## What is where

Replace `<server>` with the server's address (or `localhost` through a tunnel).

| Service | Address | Login |
|---|---|---|
| Dashboard | `http://<server>:8090` | none |
| CloudBeaver | `http://<server>:8978` | `CB_ADMIN_NAME` / `CB_ADMIN_PASSWORD` |
| PostgreSQL | `<server>:5432` | `POSTGRES_USER` / `POSTGRES_PASSWORD` |
| JupyterLab | `http://<server>:8888` | `JUPYTER_TOKEN` |
| LiteLLM | `http://<server>:4000/v1` | `LITELLM_MASTER_KEY` |
| Garage S3 | `http://<server>:3900` | `S3_ACCESS_KEY_ID` / `S3_SECRET_ACCESS_KEY` |
| Langfuse | `http://<server>:3001` | `admin@ailab.local` / `LANGFUSE_ADMIN_PASSWORD` |
| Airflow | `http://<server>:8085` | `admin` / `AIRFLOW_ADMIN_PASSWORD` |
| Grafana | `http://<server>:3000` | `admin` / `GF_SECURITY_ADMIN_PASSWORD` |
| Prometheus, Loki | `:9090`, `:3100` | none |

The values live in `~/.config/containers/systemd/.env`. Open it with the menu's **Edit settings (.env)**. The menu's **Service URLs** prints the addresses for what you installed.

## SSH tunnel

A tunnel makes a port on the server appear on your own computer. Run this on your computer, and keep it open:

```bash
ssh -L 8090:127.0.0.1:8090 -L 8888:127.0.0.1:8888 <user>@<server>
```

Then open `http://localhost:8090` and `http://localhost:8888`. Add one `-L` for each port you need. This is also the way to reach the Garage admin API:

```bash
ssh -L 3903:127.0.0.1:3903 <user>@<server>
```

## Publish address

The **publish address** decides which network address each port answers on. It is stored as `PUBLISH_ADDRESS` in `.ai-engineering-lab.conf`.

| Value | Meaning |
|---|---|
| `0.0.0.0` (or unset) | Every network interface. Anyone who can reach the server can reach the port |
| `127.0.0.1` | The server itself only. Use an SSH tunnel |
| A private or Tailscale address | Only on that interface. Use that address instead of `localhost` |

On the first install, a server that looks like it faces the internet is set to `127.0.0.1` automatically, and the installer says so. On any other server the default is every interface. A server installed before this setting existed keeps its old behavior until you change it.

See and change it:

```bash
./scripts/network-access.sh status
```

```bash
./scripts/network-access.sh
```

The second one lets you choose. **Changing it runs the installers of this server's stacks again, which restarts them.** The same screen is the menu's **Network access**.

## Firewalls

There are up to three layers. They are separate.

| Layer | What it does |
|---|---|
| Publish address | Limits which address a port answers on |
| UFW (menu: **Firewall (UFW)**) | Opens or closes the stack ports on the server |
| Your cloud provider's firewall | Security groups and the like. The lab does not configure it |

**Rootful Docker's published ports bypass UFW.** Docker writes its own firewall rules, and traffic reaches the container before UFW looks at it, so `ufw deny 5432` does not stop it. Podman and rootless Docker are filtered by UFW. If you run rootful Docker on a server others can reach, use the publish address or the provider's firewall. Details: [Container runtime](../CONTAINER-RUNTIME.md#docker-and-ufw).

Prometheus, Loki, node-exporter and cAdvisor have no password. The firewall menu never opens them to everyone.

## Known gotchas

**macOS: "ERR_ADDRESS_UNREACHABLE" in Chrome, but Terminal works.** macOS blocks apps from reaching devices on your local network until you allow it. Open **System Settings → Privacy & Security → Local Network** and turn it on for Chrome, and for any GUI database or S3 client. `ping` and `curl` from Terminal work without it, which is why this looks like a server problem. It is not.

**The page opens on the server but not from your computer.** In order: the publish address is `127.0.0.1` (use a tunnel or change it); the port is blocked by UFW or the provider's firewall; or you are on a different network.

**Garage has no web page.** Port 3900 is an API. Use an S3 client with region `garage` and path-style addressing. See [Object storage](../stacks/object-storage.md).

**Garage's admin API is on `127.0.0.1:3903` only,** by design. Use a tunnel.

**Langfuse and Airflow redirect to `localhost`.** Set `LANGFUSE_URL` and `PIPELINES_URL` in `.env` to the server's address, then run those installers again.

**CloudBeaver asks for the database password.** It does not store it. Use `POSTGRES_PASSWORD`.

## Check from your computer

```bash
curl -I http://<server>:8090
```

Expect `HTTP/1.1 200 OK`. For a database port:

```bash
nc -vz <server> 5432
```

Expect `succeeded` or `open`.

## Production

Everything is plain HTTP, and most services have one shared password. Do not put ports on the open internet. Use a VPN or tunnel, and add TLS and sign-in in front of anything that must be public. See [Known limits for production](production-limits.md).
