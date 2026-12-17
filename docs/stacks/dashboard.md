# Dashboard

A web page that shows every server and what runs on it, the RAM budget, the catalog and the learning path, and what to install next. Good starting point for learners.

It's a React app served by Caddy. No database, no login, no backend, and no access to the container runtime. Once installed it needs nothing from the internet.

| View | Shows |
|---|---|
| Overview | One row per server, with a RAM bar drawn to scale. Click a server for its services |
| Catalog | Which stack is on which server, filtered by tier or role |
| Docs | Per stack: how to use it in the lab, how to reach it from macOS, Windows, Debian or Fedora, and a link to the official documentation |
| Learning path | The six phases, what you've installed and what to start next |

Stack icons come from [Simple Icons](https://simpleicons.org) (CC0 collection) and ship inside the image. The logos are trademarks of their owners; Forgejo's is CC BY-SA 4.0. A stack without one gets a plain box.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 1 (minimum) / platform |
| You learn | Platform engineering and observability (seeing what a system is doing) |
| RAM | about 100 MB |
| Depends on | nothing |
| Cloud equivalent | none |
| Verified | Podman yes, with several servers. Docker not since the rewrite |

## Install

Menu: **Install a stack → Dashboard**, or:

```bash
./scripts/install-dashboard.sh
```

The first install builds the image on the server, which downloads Node, Caddy and the npm packages. Allow a few minutes.

## Check it

Open `http://<server>:8090`. Installed stacks should show as running. From the server:

```bash
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8090/
```

This should print `200`. There is no login.

## How it fits

- Container `ailab-dashboard`, port 8090, networks `ailab-dashboard` and `ailab-net`.
- The image (`images/dashboard/`) builds the app in `dashboard/` with Node and serves it with Caddy. Rebuilt on install and **Update containers**.
- Volume `ailab-dashboard-app`, read-only in the container, holds the [JSON files](#the-json-files) and a copy of `docs/`.
- The pages are copied on install and **Update containers**. `<server>` in a page is shown as the address of the server that runs the stack. The official documentation is a link to the project's site, so it needs the internet.
- A systemd user timer (`ai-engineering-lab-status.timer`) rewrites the status every minute. Menu actions and installers do too. Check it with `./scripts/status-timer.sh`.
- The page reloads the files every 30 seconds. A server that has been quiet for five minutes is marked.

## Several servers

Install the dashboard on one server. Each of the others sends its status to that one over SSH, every minute, using the keys [the server list](../MULTI-SERVER.md) already needs. The browser only talks to the dashboard's server, so there's no new port to open.

- Keys must work without a passphrase prompt, or the timer can't use them.
- Lingering must be on (the setup scripts do it), or the timer stops when you log out.
- A server is sent to only after it has the current server list. If one shows "No report yet", run `./scripts/sync-servers.sh`, then `./scripts/status-timer.sh run` on that server.
- What arrives is checked line by line, and only for servers in the list.

New stacks appear by themselves once they're in the catalog arrays ([Contributing](../../CONTRIBUTING.md#adding-a-stack)). To change the look, edit `dashboard/` and run the installer again.

## The JSON files

The page is built from these, and anything else that reads the lab (a TUI, say) can use them too.

| File | What's in it | Written |
|---|---|---|
| `catalog.json` | Every stack: tier, phase, needs, ports, docs link | Install, **Update containers** |
| `status.json` | What's installed and running on the dashboard's server | Every minute, menu actions, installers |
| `status/<server>.json` | The same for each other server, as it sent it | Every minute |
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
| "Couldn't read the lab's files" | Run `./scripts/install-dashboard.sh` |
| "No report since …" | On that server: `./scripts/status-timer.sh`, then `./scripts/status-timer.sh run` to see the error |
| "No report yet" | Run `./scripts/sync-servers.sh`, then the two commands above |
| The build fails | The server needs to reach Docker Hub and the npm registry |
| Page won't open from your computer | [Accessing the lab](../guides/accessing-the-lab.md) |

## For production

No login and plain HTTP (no TLS, the encryption behind `https`). Keep it off the internet. See [Known limits](../guides/production-limits.md).

## Working on the page

```bash
cd dashboard
npm ci --ignore-scripts
npm run dev
```

`dashboard/sample/` has made-up servers for this. It's never part of a build. Refresh it with `../scripts/catalog.sh > sample/catalog.json && python3 sample/generate.py`.
