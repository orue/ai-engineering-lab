# Container Runtime: Podman or Docker

The lab runs on Podman (the default) or Docker. Both can be installed on the same server. Exactly one of them is the **active runtime**: the one the stacks run on and every script acts on. You can switch the active runtime later and the installed stacks move with it. Every stack is defined twice:

| | Podman | Docker |
|---|---|---|
| Definitions | `quadlets/<stack>/` (systemd quadlets) | `compose/<stack>/compose.yaml` |
| Deployed to | `~/.config/containers/systemd/` | `~/.config/ai-engineering-lab/compose/<stack>/` |
| Runs as | your user (rootless), under `systemd --user` | rootful system daemon, or rootless per-user daemon (chosen at install) |
| Starts on boot | quadlet `WantedBy=default.target` + lingering | `restart: unless-stopped` |
| Container metrics | podman-exporter | cAdvisor |
| Image auto-update | `podman auto-update` timer | none — use `./scripts/update.sh` |

Container, volume and network names are the same on both runtimes (`postgresql`, `postgresql-data`, …). That's what lets a switch copy each volume across, lets backups taken on one runtime restore on the other, and keeps `health.sh`, `backup.sh`, `restore.sh`, `migrate.sh`, `update.sh` and `upgrade.sh` the same either way. All four stacks work on both runtimes. In a multi-server setup each server has its own active runtime, and `migrate.sh` can move a stack between servers that use different ones.

## Policy: both may be installed, only one runs

Having Podman and Docker installed side by side is fine. Having both **running** is not, so the lab keeps exactly one of them active and the other one stopped and disabled at boot. Why:

- **Data doesn't move between them.** Each runtime keeps its own volumes: rootful Docker under `/var/lib/docker`, rootless Docker under `~/.local/share/docker`, rootless Podman under `~/.local/share/containers`. A volume named `postgresql-data` on one is a different, unrelated volume on the other. Folders mounted into containers from the host (bind mounts) don't help either: rootful Docker writes files as the container's user ID (for example 999 for PostgreSQL), while rootless Podman maps that ID to a different one on the host (a subuid), so each runtime sees the other's files with the wrong owner.
- **Their networking gets in each other's way.** Docker sets the firewall's `FORWARD` policy to `DROP` and adds its own iptables chains, which stay after Docker stops, until the next reboot. That can cut Podman's containers off the network. Ports Docker publishes also skip UFW (see [Docker and UFW](#docker-and-ufw)).
- **Containers come back on their own.** Docker restarts containers with `restart: unless-stopped` whenever its daemon starts, and Podman's quadlet units start at boot. With both active, the same services start twice and clash on their ports (two PostgreSQL servers on 5432, two Grafana instances on 3000).
- **The `docker` command can lie.** Podman's `podman-docker` package installs a `docker` command that runs Podman, and a `DOCKER_HOST` set in your shell sends `docker` commands to whichever socket it names. Either way, `docker ps` may show you the wrong runtime.

How the lab enforces it:

- **The record.** `RUNTIME=` in `.ai-engineering-lab.conf` names the active runtime (below). Every script goes through the helpers in `scripts/lib-ai-engineering-lab.sh` (`engine`, `compose_cmd`, `service_ctl`, ...), so nothing calls `docker` or `podman` for the wrong one.
- **The other runtime is stopped and disabled at boot.** When you install it alongside the active one, its setup script stops and disables it right after its test run. A switch stops and disables the old runtime once the stacks run on the new one. Disabled means:
  - **Docker:** `docker.service`, `docker.socket` and `containerd.service` (rootful) or the user `docker.service` (rootless).
  - **Podman:** the user `podman.socket` and `podman-auto-update.timer`, plus the system `podman.socket` if it was enabled.

  The units it disabled are recorded in `~/.config/ai-engineering-lab/install-state` (`RUNTIME_DISABLED_<runtime>`) so they can be turned back on exactly. Nothing is ever uninstalled or deleted to do this.
- **A check before installing.** Every stack install checks this first (`check_install_prereqs`, which runs `runtime_preflight`):
  - **It stops** when the other runtime runs any container, or when a port the stack publishes is already taken.
  - **If the active runtime isn't running,** it offers to start it and enable it at boot. Without a terminal it fails, unless `AI_ENGINEERING_LAB_ASSUME_YES=1` is set.
  - **It warns** when the other runtime is running or starts at boot, when `docker` is the `podman-docker` shim, or when `DOCKER_HOST` is set to something the lab didn't set.
- **The lab never** installs `podman-docker`, sets `DOCKER_HOST` outside its own processes, points both runtimes at the same bind-mount folder, or edits iptables/nftables (only **Remove runtime** deletes a removed runtime's own chains).

## The active runtime

- **Starting runtime.** Setup asks for the runtime before anything else is installed: **Container runtime → Set up runtime** in `./ai-engineering-lab.sh`, or the first **Install a stack**. If one runtime is already installed, it's offered as the default. If both are, you pick one, and the other stays installed but unused until you switch. You can also run `./scripts/setup-podman.sh` or `./scripts/setup-docker.sh` directly; the first one to finish becomes the active runtime.
- **The record.** The active runtime is saved as `RUNTIME=podman|docker` in `~/.config/containers/systemd/.ai-engineering-lab.conf`, next to `DOCKER_MODE=rootful|rootless` (how Docker is set up, whether or not it's active). That record is the only source of truth: nothing guesses the runtime from what's installed. Every script acts on the active runtime through the helpers in `scripts/lib-ai-engineering-lab.sh`, and only `switch-runtime.sh` changes the record. Both runtimes read the same `.env` in that directory; Docker's compose projects reach it through a `.env` symlink.
- **Installing the second runtime.** **Container runtime → Install Podman / Install Docker** appears for whichever one isn't installed. It runs that setup script, which installs the runtime alongside the active one without changing `RUNTIME=`. Docker's mode (rootful or rootless) can't be changed while it's installed; remove it and install it again.
- **Header.** **Runtime** lists both: the active one first, with a colored dot and `(in use)`, then the other, e.g. `● Podman 4.9.3 (in use) · Docker 27.3.1 rootful`, or `· Docker not installed`. When the row is too narrow, it drops the Docker mode first, then the patch version, and finally shortens `Docker not installed` to `no Docker`. **Checks** and **Services** only describe the active runtime. Before setup the Runtime row is empty.
- **When the record and the server disagree** (for example `RUNTIME=podman` but Podman isn't installed), the header and **Checks** show an error with the fix, and stack scripts stop. The record is never changed automatically. Reinstall the runtime with its setup script, or, if the other one is installed, make it active (**Make the other runtime active**, or `./scripts/switch-runtime.sh --activate docker`).
- **`podman-docker`.** Podman's `podman-docker` package provides a `docker` command; it isn't treated as Docker. `setup-docker.sh` stops while it's installed instead of removing it, because it belongs to Podman.

## Checking the runtimes

**Container runtime → Runtime status** in the menu, or:

```bash
./scripts/runtime-status.sh
```

It changes nothing. Example, after switching from Docker to Podman:

```text
                    Podman                                   Docker
  Installed         yes, 4.9.3                               yes, 27.3.1 (rootful)
  Active (RUNTIME=) yes                                      no
  Running           podman.socket, podman-auto-update.timer  no
  Enabled at boot   podman.socket, podman-auto-update.timer  no
  Containers        7 running                                0 (daemon stopped)
  Volumes           8                                        ? (daemon stopped)
  Quadlet files     7 in ~/.config/containers/systemd (7 from this project)  —

  Active runtime: Podman (RUNTIME=podman in ~/.config/containers/systemd/.ai-engineering-lab.conf)

  Checks
  ✓ Docker (inactive) is stopped and disabled at boot
  ✓ Podman (active) is running
  ✓ `docker` isn't Podman's shim, and DOCKER_HOST isn't redirecting it

  ✓ One active runtime — nothing to fix.
```

| Row | Meaning |
|---|---|
| Installed | The version, or `no`. Podman's `podman-docker` shim doesn't count as Docker |
| Active (RUNTIME=) | Whether this is the runtime recorded in `.ai-engineering-lab.conf` |
| Running | The runtime's units that are running: Docker's daemon (`docker.service`, `docker.socket`, `containerd.service`, or the user `docker.service` when rootless); Podman's user `podman.socket` (Podman has no daemon) |
| Enabled at boot | The same units, if they're enabled at boot |
| Containers / Volumes | Counted live (`ps`, `volume ls`). `daemon stopped` when Docker isn't running; `can't query` when rootful Docker needs sudo and none was given |
| Quadlet files | Podman container definitions in `~/.config/containers/systemd/` and `/etc/containers/systemd/`; these start containers at boot whichever runtime is active. Also the stacks a switch parked |

Below the table come the **Checks**. Each one gets ✓, `!` (warning) or ✗ (conflict), with the command that fixes it:

- **✗ Both runtimes run containers.** The script exits with status 1.
- **! The inactive runtime** runs containers, is running, or starts at boot.
- **! The active runtime** isn't running, or doesn't start at boot.
- **! Podman quadlets** would start containers while Docker is active.
- **! The `docker` command is ambiguous:** it's Podman's `podman-docker` shim, or `DOCKER_HOST` is set to something the lab didn't set. A `DOCKER_HOST` pointing at the rootless Docker socket while rootless Docker is set up is fine.
- **! A switch didn't finish.**

With no conflict, it exits with status 0, even when it shows warnings.

## Switching the active runtime

**Container runtime → Switch active runtime** (shown while both runtimes are installed), or:

```bash
./scripts/switch-runtime.sh            # asks: copy the data, or start fresh
./scripts/switch-runtime.sh --dry-run  # run the checks and show what would happen; change nothing
./scripts/switch-runtime.sh --fresh    # start the stacks on the new runtime with empty data
./scripts/switch-runtime.sh --yes      # no questions (copies the data unless --fresh)
./scripts/switch-runtime.sh --rollback # roll back a switch that was interrupted
```

Nothing changes until you confirm. The one exception: the runtime you're switching to is normally stopped, so it's started (not enabled at boot) to check it, and stopped again if you cancel. `--dry-run` doesn't even do that; it skips the checks that need it and says so. First it checks that both runtimes are reachable and the new one is fully set up (daemon, compose plugin, lingering). Then it lists the stacks installed on the current runtime and what will happen to them, and everything that runs or is stored on it: the number of running containers and volumes, plus by name the containers and volumes that aren't this project's. Those **don't move**: they stay on the old runtime only (see [What doesn't carry over](#what-doesnt-carry-over)). It asks whether to **copy their data** (recommended) or **start fresh**, and asks you to type `SWITCH`. Then:

0. **Start the new runtime and enable it at boot.**
1. **Back up** any volumes the new runtime already has from an earlier switch, to `~/.local/state/ai-engineering-lab/switch/<timestamp>/`, before anything overwrites them.
2. **Stop the stacks on the old runtime.** Nothing there is deleted. Under Podman, the services are stopped and their quadlet files are moved to `~/.config/ai-engineering-lab/parked/podman/<stack>/`, so they don't start at boot; the volumes stay. Under Docker, `docker compose stop` stops the containers; they and their volumes stay, and `unless-stopped` keeps them down after a reboot. Only one runtime's stacks run at a time, so ports such as 8443, 9090 and 3000 never clash, and the script checks that they're free before going on.
3. **Make the new runtime active** (`RUNTIME=` in `.ai-engineering-lab.conf`).
4. **Install the same stacks** on it with their normal install scripts.
5. **Copy the data:** each stack is stopped on the new runtime, every volume is streamed from the old runtime into the same-named volume on the new one through helper containers (the same way `migrate.sh` moves volumes between servers, preserving in-container ownership), and the stack is started again. With **start fresh**, this step is skipped, and volumes the new runtime already had are emptied (after the backup in step 1).
6. **Check** that every service is running and passes its health check (up to 3 minutes; a service that's still starting by then gives a warning, not a failure).
7. **Stop the old runtime and disable it at boot** (see [Policy](#policy-both-may-be-installed-only-one-runs)). It isn't uninstalled, and its containers, volumes and images stay. Under Podman, containers that aren't this project's are stopped too (`podman stop --all`); under Docker, stopping the daemon stops them. If this step fails, the switch still counts as done and the script prints the command to finish it.
8. **Recommend a reboot.** The old runtime's firewall rules and network interfaces (Docker's iptables chains and `FORWARD DROP` policy, `docker0`, `podman0`) stay until the next boot. The script doesn't touch iptables or nftables itself, because those rules are shared with UFW and anything else on the host. Rebooting is the safe way to clear them. Afterwards, `./scripts/runtime-status.sh` should show only the new runtime running.

**If any step fails, or you press Ctrl+C, it rolls back:** the stacks on the new runtime are stopped (their volumes are kept), the old runtime is started and enabled at boot if it was stopped, recorded as active again, and its stacks are brought back and checked. The new runtime is stopped and disabled at boot again. A switch that's killed outright (for example by a reboot) leaves a marker (`RUNTIME_SWITCH_IN_PROGRESS` in `~/.config/ai-engineering-lab/install-state`). **Checks** then shows "runtime switch unfinished", and **Container runtime → Roll back unfinished switch** (`./scripts/switch-runtime.sh --rollback`) finishes the rollback. Switching, removing a runtime and Uninstall / Reset are blocked until it's done.

Every step, and its output, is logged to `~/.local/state/ai-engineering-lab/logs/switch-<from>-to-<to>-<timestamp>.log`.

**What's left on the old runtime.** The stacks you moved stay there, stopped, with their containers (Docker) and volumes, so the data you had before the switch is still there. Switching back copies the current data over them again (backing up the old copy first). To free the space, remove that runtime (below), or use **Uninstall / Reset**, which removes them too.

**`--activate <runtime>`** (**Make the other runtime active**) is for when the active runtime is gone or runs no stacks. It also starts the new runtime, enables it at boot, and stops and disables the previous one if it's still installed.

**Stacks that only work on one runtime.** A stack can be limited to one runtime in `STACK_RUNTIMES` in `scripts/lib-ai-engineering-lab.sh`. While such a stack is installed, switching away from its runtime is blocked. None of the current stacks has a limit.

## What doesn't carry over

Each runtime has its own storage. Switching doesn't share anything between them; it copies the lab stacks' volumes (unless you choose **start fresh**) and installs the stacks again on the new runtime. Everything else stays where it was:

| | What happens on a switch |
|---|---|
| **Volumes** | The lab's volumes (`postgresql-data`, `cloudbeaver-data`, `garage-data`, `garage-meta`, `ollama-data`, `jupyter-work`, `jupyter-packages`, `dashboard-app`, `caddy-proxy-data`, `caddy-proxy-config`, `prometheus-data`, `grafana-data`) are copied unless you start fresh. Any other volume stays on the old runtime only |
| **Images** | Not copied. The new runtime pulls the images it needs, with the same pinned versions |
| **Networks** | Not copied. Each stack's network is created again by the new runtime, with the same name |
| **Containers** | Not copied. They're created again from the definitions; the old ones stay, stopped |
| **Definitions** | Podman uses the quadlets in `quadlets/<stack>/`, Docker the compose files in `compose/<stack>/`. The lab keeps both in sync. Containers you created yourself, with `docker run`, a compose file or a quadlet of your own, don't exist on the other runtime |
| **Bind mounts** | The lab doesn't use host folders for data. If you add one, don't let both runtimes use the same folder: the file owners differ (see [Policy](#policy-both-may-be-installed-only-one-runs)) |

## Migrating data by hand

Copying volumes during a switch is the easiest route and keeps the data byte for byte. Move data by hand instead when:

- you switched with **start fresh**,
- the data lives in containers or volumes that aren't this project's, or
- you'd rather move it in a format the application itself understands.

The switch prints a pointer here.

**Any lab volume, as files.** Archives made by `backup.sh` don't depend on the runtime that made them. Back up before switching, then restore on the new runtime after the switch:

```bash
./scripts/backup.sh               # on the old runtime: pick the stacks
./scripts/restore.sh --from <dir> # on the new runtime, after the switch
```

**PostgreSQL** (`postgresql-data`). A dump survives version and runtime changes, and doesn't depend on file ownership:

```bash
# On the old runtime, before switching (Podman shown; use docker exec under Docker)
podman exec postgresql pg_dumpall -U "$POSTGRES_USER" > ~/pg-all.sql

# After the switch, with the stack installed on the new runtime
docker exec -i postgresql psql -U "$POSTGRES_USER" -d postgres < ~/pg-all.sql
```

`POSTGRES_USER` is in your `.env`. Restore into a fresh database: on one that already has the data you get "already exists" errors. CloudBeaver's saved servers and settings (`cloudbeaver-data`) are small; recreate them or restore the volume with `restore.sh`.

**Monitoring** (`prometheus-data`, `grafana-data`):

- **Grafana:** its dashboards and data source are provisioned from `configs/monitoring/`, so they come back by themselves. Only dashboards you made or edited in the UI live in `grafana-data`. Export them as JSON (Dashboard → Share → Export) and import them on the new runtime, or restore the volume.
- **Prometheus:** usually it's simplest to let it collect fresh metrics. To keep the history, restore `prometheus-data` with `restore.sh`. Note that under Docker, cAdvisor replaces podman-exporter, so container metrics have different names on each runtime.

**Caddy Proxy** (`caddy-proxy-data`). This volume holds the internal certificate authority your devices trust. Restore it to keep that CA. If you start fresh, Caddy makes a new CA, and you trust it again as in [HTTPS-SETUP.md](HTTPS-SETUP.md).

**Dashboard** (`dashboard-app`). There's nothing to migrate: the install script fills the volume from the repository and `status.json` is rewritten by the next install, update, health check or removal.

**Your own containers.** Recreate them on the new runtime from their compose files or quadlets. For their volumes, stream them across with a helper container, which keeps ownership as the container sees it:

```bash
podman run --rm -v my-volume:/data:ro docker.io/library/alpine tar czf - -C /data . \
  | docker run --rm -i -v my-volume:/data docker.io/library/alpine tar xzf - -C /data
```

Both runtimes have to be running for this. Start the stopped one temporarily (`sudo systemctl start docker`, or `systemctl --user start podman.socket`), and stop it again when you're done.

## Scripts

| Script | What it does |
|---|---|
| `./scripts/setup-podman.sh` | Install and configure Podman. It becomes the active runtime if none is set up yet |
| `./scripts/setup-docker.sh [--mode rootful\|rootless]` | Install Docker Engine from Docker's apt repo. It becomes the active runtime if none is set up yet |
| `./scripts/runtime-status.sh` | Show both runtimes side by side and any conflict; changes nothing (**Runtime status**) |
| `./scripts/switch-runtime.sh [--dry-run\|--fresh\|--yes\|--rollback\|--activate <rt>]` | Switch the active runtime and move the stacks (**Switch active runtime**) |
| `./scripts/update-runtime.sh [--runtime podman\|docker]` | Update an installed runtime's packages (the active one by default), or pin a Docker version |
| `./scripts/uninstall-runtime.sh [--runtime <rt>] [--dry-run\|--verify]` | Completely remove a runtime and verify nothing is left (**Remove runtime**) |
| `./scripts/upgrade-os.sh [--lts\|--latest]` | Upgrade Ubuntu (also how you get a newer Podman) |

All of them are also in the **Container runtime** section and under **Upgrade Ubuntu release** in `./ai-engineering-lab.sh`.

The setup scripts record what they change on the host (whether they enabled lingering, created the `docker` group or added you to it, wrote the rootless AppArmor profile, added subuid/subgid ranges) in `~/.config/ai-engineering-lab/install-state`, so an uninstall undoes only what the project did.

## Removing a runtime

```bash
./scripts/uninstall-runtime.sh --dry-run                # list what would go
./scripts/uninstall-runtime.sh [--runtime podman|docker] # remove it
./scripts/uninstall-runtime.sh --verify                  # just run the checks
```

In the menu this is **Remove runtime**. With both runtimes installed it asks which one to remove.

- **The inactive runtime** can be removed at any time (except during an unfinished switch). Stacks an earlier switch left stopped on it are deleted with it, together with their volumes. The summary names them first. The active runtime's stacks aren't touched.
- **The active runtime** can't be removed while stacks are installed on it. Switch them to the other runtime first, or remove them with **Uninstall / Reset**. Once it's removed and verified, `RUNTIME=` is cleared. If the other runtime is installed, the menu asks whether to make it the active one (`./scripts/switch-runtime.sh --activate <rt>`), and offers to start any stacks an earlier switch left stopped there. If you say no, or nothing else is installed, the menu restarts in the pre-setup state and offers **Set up runtime**.

It shows the plan (the same list `--dry-run` prints), asks you to type the runtime's name (`podman` or `docker`), and runs these steps, logging every action to `~/.local/state/ai-engineering-lab/logs/`:

1. **Stop everything:** all containers and pods, `podman system reset --force` or `docker system prune -a --volumes`, and the runtime's system and user units (`podman.socket`, `podman-auto-update.timer`, `docker.service`, `docker.socket`, `containerd.service`, the rootless user daemon).
2. **Purge packages** with `apt-get purge` (Podman: podman, buildah, skopeo, conmon, containers-common, netavark, aardvark-dns, slirp4netns, passt, fuse-overlayfs, crun, ...; Docker: docker-ce, docker-ce-cli, containerd.io, the buildx/compose plugins, rootless extras, and Ubuntu's docker.io/containerd/runc). A package is kept if purging it would also remove something else, such as the other runtime. Then autoremove, limited to packages this runtime pulled in. Packages that were already orphaned are left alone, and core system packages (apparmor, git, openssh, systemd, python3, ...) are marked manually installed rather than removed.
3. **Remove leftover files.** Podman: `/var/lib/containers`, `/etc/containers`, `/run/containers`, `~/.local/share/containers`, `~/.config/containers`, `~/.cache/containers`, and the parked quadlets in `~/.config/ai-engineering-lab/parked/podman`. Docker: `/var/lib/docker`, `/var/lib/containerd`, `/etc/docker`, `~/.docker`, `~/.local/share/docker`, the rootless user unit, Docker's apt source and keyring, and the compose deploy folder. `.env` and `.ai-engineering-lab.conf` are kept. They live in `~/.config/containers/systemd`, so a Podman removal copies them to `~/.local/state/ai-engineering-lab/runtime-removal/` before changing anything and puts them back right after the delete; if the run is interrupted, the next run of any script puts them back. Deleting them is **Uninstall / Reset**'s job.
4. **Undo system changes:** the runtime's network interfaces (`docker0`, `br-…`, `podman0`, `cni-podman*`) and its iptables/ip6tables chains and nftables tables (UFW's are never touched). Lingering is turned off only when the install record shows this project enabled it and the other runtime doesn't need it, and kept otherwise. The AppArmor profile and the `docker` group are removed when the record shows the project created them; with no record, you're asked, and the default is to keep them. `/etc/subuid` and `/etc/subgid` are never touched.
5. **Verify:** `command -v`, dpkg, system and user units, directories, `ip link`, and iptables/nftables each get ✓ or ✗. Only when every check passes is the record updated: `RUNTIME=` is cleared if this was the active runtime, and `DOCKER_MODE=` if it was Docker. If anything is left, the script exits non-zero, keeps the record and marks the removal unfinished (`RUNTIME_REMOVAL_INCOMPLETE` in `~/.config/ai-engineering-lab/install-state`). The menu then keeps showing **Remove runtime**, even once the packages are gone, and **Checks** says to finish it. Running it again is safe: every step skips what's already gone, so on a clean server it changes nothing and the checks still pass.

> **Warning:** Remove runtime deletes **every** container, image, volume and network of that runtime, including ones you created outside this project. Back up anything you want to keep first.

## Rootful vs rootless Docker

- **Rootful** is Docker's standard setup: a system `docker.service`. You can add yourself to the `docker` group, which effectively gives root on the host. Without the group, the lab scripts run `docker` through `sudo`.
- **Rootless** runs a per-user daemon, the same way Podman runs here. `setup-docker.sh` installs `docker-ce-rootless-extras`, sets up subuid/subgid, and adds an AppArmor profile for `rootlesskit`, which Ubuntu 24.04+ requires. It also enables lingering and starts `systemctl --user docker`. The lab scripts set `DOCKER_HOST` themselves. For interactive use, add this to `~/.bashrc`:

  ```bash
  export DOCKER_HOST=unix://$XDG_RUNTIME_DIR/docker.sock
  ```

  Known limits: cAdvisor sees less detail, and containers reach host ports through `host.containers.internal` less reliably than under rootful Docker.

## Updating the runtime

```bash
./scripts/update-runtime.sh                    # the active runtime
./scripts/update-runtime.sh --runtime docker   # the other installed one
```

With both installed, the menu asks which one to update.

- **Update** upgrades only the runtime's packages:
  - Docker: the latest stable from Docker's repo.
  - Podman: the newest build Ubuntu ships for this release.

  It shows installed → new versions first, then restarts the runtime and its running stacks (and runs `health.sh` for the active runtime).
- **Install a specific Docker version** (Docker only) lets you pick a `docker-ce` version and optionally hold it there with `apt-mark hold`.
- **Newer Podman** explains the options below and opens `upgrade-os.sh`.

### Why "latest Podman" means a newer Ubuntu

Ubuntu backports fixes but not new Podman releases, and upstream Podman publishes no Ubuntu packages. Ubuntu 24.04 ships Podman 4.9 and 26.04 LTS ships 5.7. The supported way to a newer Podman is a newer Ubuntu.

## Upgrading Ubuntu

```bash
./scripts/upgrade-os.sh --lts       # latest LTS (e.g. 24.04 → 26.04)
./scripts/upgrade-os.sh --latest    # latest release, including interim ones
```

Run it once to upgrade. It does the following:

1. Checks there is at least 5 GB free and no reboot pending.
2. Offers a volume backup.
3. Runs `apt full-upgrade`.
4. If you're on SSH with UFW active, offers to open port 1022 temporarily for the upgrader's fallback sshd.
5. Stops the stacks.
6. Runs `do-release-upgrade`.

**Reboot, then run it again.** The second run:

1. Points Docker's apt repo at the new release. The upgrader disables third-party repos, and the script falls back to the newest codename Docker publishes.
2. Updates every installed runtime.
3. Closes port 1022.
4. Restarts the stacks and runs `health.sh`.

With `--latest`, the script tells you when another release is available after that, so you can upgrade again.

## Docker and UFW

UFW doesn't filter ports that **rootful** Docker publishes. Docker writes its own iptables rules, and traffic to a published port takes them before UFW's rules are consulted, so `ufw deny 5432` doesn't stop it. Podman and rootless Docker publish ports as ordinary user processes, which UFW does filter. See [Docker's notes on UFW](https://docs.docker.com/engine/network/packet-filtering-firewalls/#docker-and-ufw).

Under rootful Docker:

- **Publish only what must be reachable, and bind it to an address.** In a compose file, `"127.0.0.1:5432:5432"` makes a port reachable only from the server itself, and `"192.168.1.10:5432:5432"` only on that interface. The lab's compose files publish on all interfaces (`"5432:5432"`) so that the stacks behave the same on both runtimes. To narrow that down, edit the deployed copy in `~/.config/ai-engineering-lab/compose/<stack>/compose.yaml` and run `./scripts/update.sh`. A `git pull` doesn't overwrite it, but reinstalling the stack does.
- **Use the `DOCKER-USER` chain** for firewall rules Docker must respect. Docker sends forwarded traffic through it first and never changes it. For example, to allow PostgreSQL only from the LAN:

  ```bash
  sudo iptables -I DOCKER-USER -p tcp -m conntrack --ctorigdstport 5432 --ctdir ORIGINAL ! -s 192.168.1.0/24 -j DROP
  ```

  Rules added this way don't survive a reboot unless you save them (for example with `iptables-persistent`). The lab never adds them for you.
- **Prefer one entry point.** Reach the web services through Caddy Proxy on 8443 ([HTTPS-SETUP.md](HTTPS-SETUP.md)) or a VPN ([REMOTE-ACCESS.md](REMOTE-ACCESS.md)) rather than opening each port.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| A stack install stops with "Ports ... are already in use" | Something else listens on the port, often the other runtime's copy of the stack, or a service installed on the host (a system PostgreSQL on 5432) | `sudo ss -ltnp 'sport = :5432'` shows who. If it's the other runtime: `./scripts/runtime-status.sh`, then stop it with the command it prints. If it's a host service, stop or move it |
| "Both runtimes are running containers" | The inactive runtime was started by hand, or its containers came back with its daemon | Stop it: `sudo systemctl disable --now docker.service docker.socket containerd.service` (rootful Docker), `systemctl --user disable --now docker.service` (rootless Docker), or `podman stop --all && systemctl --user disable --now podman.socket podman-auto-update.timer` (Podman). Or move the lab to it with a switch |
| Podman containers have no network (no DNS, can't reach the internet or other servers) after Docker ran | Docker set the `FORWARD` policy to `DROP` and left its iptables chains behind; they stay after Docker stops | Make sure Docker is stopped and disabled (`./scripts/runtime-status.sh`), then reboot. Don't flush iptables by hand: UFW's rules live there too |
| Permission denied on files in a mounted folder | The folder was written by the other runtime: rootful Docker writes as the container's user ID, rootless Podman maps it to a subuid | Don't share host folders between runtimes. Move the data with a helper container or the application's own export (see [Migrating data by hand](#migrating-data-by-hand)). For a folder only Podman uses, `podman unshare chown -R <uid>:<gid> <dir>` fixes the owner |
| `docker` shows Podman's containers, or `docker --version` prints "podman" | Podman's `podman-docker` shim is installed, or `DOCKER_HOST` points at Podman's socket | `./scripts/runtime-status.sh` says which. Remove the shim with `sudo apt-get remove podman-docker`, and remove `DOCKER_HOST` from `~/.bashrc`, `~/.profile` or `/etc/environment` |
| Containers of the inactive runtime came back after a reboot | That runtime is still enabled at boot: Docker restarts `unless-stopped` containers when its daemon starts, and Podman starts every quadlet in `~/.config/containers/systemd/` and `/etc/containers/systemd/` | `./scripts/runtime-status.sh` shows what's enabled. Disable it with the command it prints. For Podman quadlets that aren't this project's, move the files out of those folders and run `systemctl --user daemon-reload` |
| A stack install says the active runtime "isn't running" | It was stopped or disabled, for example by hand | Answer yes to start it and enable it at boot, or run the command it prints. In scripts without a terminal, set `AI_ENGINEERING_LAB_ASSUME_YES=1` |
