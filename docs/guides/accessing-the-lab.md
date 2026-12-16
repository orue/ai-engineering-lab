# Accessing the lab from your computer

For everyone who uses the lab from another computer. The lab runs on a server. You reach it from your computer with a browser, a database client or an S3 client. This page covers the ways in and what goes wrong.

## Pick a way in

- **Same network** (home or office): use the server's IP address. See [LAN access](../LAN-ACCESS.md).
- **Cloud server, or ports limited to the server itself:** use an SSH tunnel. It works everywhere and needs no firewall change.
- **Always on, from anywhere:** a VPN (a private, encrypted network) such as Tailscale or WireGuard. See [Remote access](../REMOTE-ACCESS.md).

If you're not sure, use a tunnel.

## What's where

Replace `<server>` with the server's address, or `localhost` through a tunnel. Values are in `~/.config/containers/systemd/.env` (menu: **Edit settings (.env)**). **Service URLs** in the menu lists what you installed.

| Service | Address | Login |
|---|---|---|
| Dashboard | `http://<server>:8090` | none |
| pgAdmin | `http://<server>:5050` | `PGADMIN_DEFAULT_EMAIL` / `PGADMIN_DEFAULT_PASSWORD` |
| PostgreSQL | `<server>:5432` | `POSTGRES_USER` / `POSTGRES_PASSWORD` |
| JupyterLab | `http://<server>:8888` | `JUPYTER_TOKEN` |
| LiteLLM | `http://<server>:4000/v1` | `LITELLM_MASTER_KEY` |
| Garage S3 | `http://<server>:3900` | `S3_ACCESS_KEY_ID` / `S3_SECRET_ACCESS_KEY` |
| Langfuse | `http://<server>:3001` | `admin@ailab.local` / `LANGFUSE_ADMIN_PASSWORD` |
| Airflow | `http://<server>:8085` | `admin` / `AIRFLOW_ADMIN_PASSWORD` |
| Grafana | `http://<server>:3000` | `admin` / `GF_SECURITY_ADMIN_PASSWORD` |
| Prometheus, Loki | `:9090`, `:3100` | none |

## SSH tunnel

A tunnel makes a server port show up on your computer. Run this on your computer and leave it open:

```bash
ssh -L 8090:127.0.0.1:8090 -L 8888:127.0.0.1:8888 <user>@<server>
```

Then open `http://localhost:8090` and `http://localhost:8888`. Add one `-L` per port. The same way reaches Garage's admin API on port 3903.

## Publish address

This setting decides which network address each port answers on. It's `PUBLISH_ADDRESS` in `.ai-engineering-lab.conf`.

- `0.0.0.0` or unset: every interface. Anyone who can reach the server can reach the port.
- `127.0.0.1`: only the server itself. Use a tunnel.
- A private or Tailscale address: only on that interface. Use that address instead of `localhost`.

On the first install, a server that looks internet-facing gets `127.0.0.1` and the installer says so. Any other server gets every interface. Servers installed before this setting existed keep the old behavior until you change it.

```bash
./scripts/network-access.sh status
```

```bash
./scripts/network-access.sh
```

The second lets you choose a new address. **Changing it re-runs the installers of this server's stacks, which restarts them.** The menu entry is **Network access**.

## Firewalls

Three layers, all separate: the publish address, UFW (Ubuntu's firewall, menu: **Firewall (UFW)**), and your cloud provider's firewall. The lab only configures the first two.

**Rootful Docker's published ports bypass UFW.** Docker writes its own rules, so `ufw deny 5432` doesn't stop it. Podman and rootless Docker go through UFW normally. On rootful Docker, limit access with the publish address or your provider's firewall ([details](../CONTAINER-RUNTIME.md#docker-and-ufw)).

The firewall menu never opens Prometheus, Loki, node-exporter or cAdvisor to everyone, because they have no password.

## Common problems

**Mac: `ERR_ADDRESS_UNREACHABLE` in Chrome, but Terminal works.** macOS blocks apps from reaching your local network until you allow it. Go to **System Settings → Privacy & Security → Local Network** and turn it on for Chrome and any GUI database or S3 client. `ping` and `curl` work without it, which is why this looks like a server problem.

**Page works on the server, not from your computer.** Check, in order: the publish address is `127.0.0.1`; UFW or your provider's firewall blocks the port; you're on a different network.

**Garage has no web page.** Port 3900 is an API. Use an S3 client with region `garage` and path-style addressing ([Object storage](../stacks/object-storage.md)). Its admin API listens on `127.0.0.1:3903` only, so use a tunnel.

**Langfuse and Airflow redirect to `localhost`.** Set `LANGFUSE_URL` and `PIPELINES_URL` in `.env` to the server's address, then run those installers again.

**pgAdmin asks for the database password.** The registered server has none saved. Use `POSTGRES_PASSWORD`.

## Test from your computer

```bash
curl -I http://<server>:8090
```

You should get `200 OK`. For a database port:

```bash
nc -vz <server> 5432
```

You should see `succeeded` or `open`.

## For production

Everything is plain HTTP, and most services have one shared password. Don't put these ports on the open internet. Use a VPN or tunnel, and add TLS (the encryption behind `https`) and sign-in in front of anything that has to be public ([Known limits](production-limits.md)).
