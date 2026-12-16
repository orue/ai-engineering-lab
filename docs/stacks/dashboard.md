# Dashboard

A web page that shows the catalog by tier and learning phase, what's installed and running on this server, the RAM budget, and what to install next. Good starting point for learners.

It's a static page served by Caddy. No database, no login, and no access to the container runtime.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 1 (minimum) / 1-sql |
| You learn | Platform engineering and observability (seeing what a system is doing) |
| RAM | about 100 MB |
| Depends on | nothing |
| Cloud equivalent | none |
| Verified | Docker yes. Podman no |

## Install

Menu: **Install a stack → Dashboard**, or:

```bash
./scripts/install-dashboard.sh
```

## Check it

Open `http://<server>:8090`. Installed stacks should show as running. From the server:

```bash
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8090/
```

This should print `200`. There is no login.

## How it fits

- Container `ailab-dashboard`, port 8090, networks `ailab-dashboard` and `ailab-net`. Image `caddy:2.11.2-alpine`.
- Volume `ailab-dashboard-app` (read-only in the container) holds the site and three JSON files ([below](#the-json-files)).
- `catalog.json` comes from `./scripts/catalog.sh`, refreshed on install and **Update containers**.
- The host writes `status.json` after menu actions, installers, `health.sh` and `update.sh`. If you start or stop a service by hand, the page is stale until one of those runs.
- The page only shows this server's states for now.

New stacks appear by themselves once they're in the catalog arrays ([Contributing](../../CONTRIBUTING.md#adding-a-stack)). To change the look, edit `configs/dashboard/` and run the installer again.

## The JSON files

The page is built from these, and anything else that reads the lab (a TUI, say) can use them too.

| File | What's in it | Written |
|---|---|---|
| `catalog.json` | Every stack: tier, phase, needs, ports, docs link | Install, **Update containers** |
| `status.json` | What's installed and running on one server | Menu actions, installers, `health.sh`, `update.sh` |
| `servers.json` | Every server, what's placed on it and its last scan | With `status.json` |

Each starts with `schema` (now `1`). It goes up when a field is removed, renamed or changes meaning. New fields don't change it, so ignore what you don't know. `version` in `catalog.json` and `lab_version` in `status.json` are the lab release, not the schema. Times are UTC, such as `2026-01-31T12:00:00Z`; backup times are Unix seconds.

`status.json`:

| Field | Meaning |
|---|---|
| `updated`, `lab_version` | When it was written, and by which release |
| `runtime` | `podman` or `docker` |
| `this_server` | This server's name, as in `servers.json` |
| `host_ram_mb` | Total RAM, or `0` if unknown |
| `installed_ram_mb` | Catalog estimate for the installed stacks |
| `backup` | `null`, or `result` (`ok` or not), `last_run` and `last_ok` |
| `stacks.<key>.state` | `running`, `partial`, `failed`, `stopped`, `not-installed`, `elsewhere` or `external` |
| `stacks.<key>.host` | `localhost`, or the address of the server it's placed on |
| `stacks.<key>.services` | Unit name to `running`, `stopped` or `failed` |

"Coming soon" isn't a state here: it's `status: "planned"` in `catalog.json`.

`servers.json`:

| Field | Meaning |
|---|---|
| `generated` | When it was written |
| `mode` | `single` or `multi` |
| `this_server`, `registry_serial` | Which server wrote it, and from which [server list](../MULTI-SERVER.md) |
| `servers[].name` | Server name |
| `servers[].address` | Its address, or `null` on a single server (use the page's own) |
| `servers[].placed` | Stacks placed on it. Empty on a single server; monitoring agents aren't placed |
| `servers[].profile` | `null` until [scanned](../SERVER-SCAN.md), else the fields below (`null` when unknown) |

`profile`: `scanned_at`, `arch`, `cpu_model`, `cpus`, `ram_total_mb`, `disk_free_storage_gb`, `gpu`, `gpu_model`, `gpu_count`, `gpu_vram_mb`, `os_id`, `os_version`. Another server's scan is the one taken when the lab last proposed where stacks go, so it can be old.

There's no login, so these files leave out passwords, SSH users, paths, public addresses, open ports and firewall state.

## Back up and remove

Nothing to back up. The installer rebuilds the volume.

## When it breaks

| Problem | Fix |
|---|---|
| "No status.json yet" | Run any installer, or `./scripts/health.sh` |
| States look wrong | Run `./scripts/health.sh` |
| Page won't open from your computer | [Accessing the lab](../guides/accessing-the-lab.md) |

## For production

No login and plain HTTP (no TLS, the encryption behind `https`). Keep it off the internet. See [Known limits](../guides/production-limits.md).
