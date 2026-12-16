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
- Volume `ailab-dashboard-app` (read-only in the container) holds the site, `catalog.json` and `status.json`.
- `catalog.json` comes from `./scripts/catalog.sh`, refreshed on install and **Update containers**.
- The host writes `status.json` after menu actions, installers, `health.sh` and `update.sh`. If you start or stop a service by hand, the page is stale until one of those runs.
- It only shows this server. With several servers, each has its own.

New stacks appear by themselves once they're in the catalog arrays ([Contributing](../../CONTRIBUTING.md#adding-a-stack)). To change the look, edit `configs/dashboard/` and run the installer again.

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
