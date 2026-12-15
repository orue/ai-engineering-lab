# Dashboard

**For:** everyone. Learners use it as a map of the lab. Engineers use it to see what is installed and what the RAM budget allows.

| | |
|---|---|
| Tier | 1: minimum |
| Learning phase | 1-sql |
| RAM (estimate) | about 100 MB (memory limit 128 MB) |
| Depends on | nothing |
| Skills | platform engineering, observability |
| Cloud equivalent | none (the catalog shows `-`) |
| Verified on a real server | Docker: yes. Podman: no |

## What it is

A web page that shows the catalog of stacks by tier and learning phase, which ones are installed and running on this server, the RAM budget, and what to install next.

It is a **static page**: a Caddy file server serves a site and two JSON files. No database, no login, and no access to the container runtime.

## Install

Menu: **Install a stack → Dashboard**. Or:

```bash
./scripts/install-dashboard.sh
```

The installer writes the site, `catalog.json` and `status.json` into the `ailab-dashboard-app` volume and starts the container.

## Check it works

Open `http://<server>:8090`. Expect the catalog with the stacks you installed marked as running.

Or from the server:

```bash
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8090/
```

Expect `200`.

## Reach it

| What | Address | Credentials |
|---|---|---|
| Dashboard | `http://<server>:8090` | none |

Anyone who can reach port 8090 can see what you run. See [Production notes](#production-notes).

## How it connects

| | |
|---|---|
| Container | `ailab-dashboard` |
| Port | 8090 (inside: 80) |
| Networks | `ailab-dashboard` and `ailab-net` |
| Volume | `ailab-dashboard-app`, mounted read-only into the container |
| Image | `caddy:2.11.2-alpine` |

The container knows nothing about the other stacks. The host writes `status.json` after menu actions, installers, `health.sh` and `update.sh`. If you start or stop a service by hand, the dashboard stays stale until one of these runs.

`catalog.json` comes from `./scripts/catalog.sh`. It is refreshed on install and on **Update containers**.

## Swap or extend

- **Add a stack to it:** add the stack to the catalog arrays in `scripts/lib-ai-engineering-lab.sh`. The dashboard needs no change. See [Contributing](../../CONTRIBUTING.md#adding-a-stack).
- **Change the look:** edit `configs/dashboard/` (`index.html`, `style.css`, `app.js`), then run the installer again.
- It lists this server's stacks only. With several servers, each has its own dashboard.

## Backup and removal

- Nothing to back up: everything in the volume is rebuilt by the installer.
- **Remove a stack** (either option) just removes it.

## Common failures

| Symptom | Cause | Fix |
|---|---|---|
| "No status.json yet: states show as not installed" | The status file was not written | Run any installer, or `./scripts/health.sh` |
| States do not match reality | `status.json` is stale | Run `./scripts/health.sh` |
| Page does not open from your computer | Publish address or firewall | [Accessing the lab](../guides/accessing-the-lab.md) |

## Production notes

- No login and plain HTTP. Do not expose it to the internet.
- It shows the state at the last refresh, not live.
- See [Known limits for production](../guides/production-limits.md).
