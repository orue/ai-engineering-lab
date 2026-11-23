# Container Runtime: Podman or Docker

The lab runs on Podman (the default) or Docker. Both can be installed on the same server. Exactly one of them is the **active runtime**: the one the stacks run on and every script acts on. You can switch the active runtime later and the installed stacks move with it. Every stack is defined twice:

| | Podman | Docker |
|---|---|---|
| Definitions | `quadlets/<stack>/` (systemd quadlets) | `compose/<stack>/compose.yaml` |
| Deployed to | `~/.config/containers/systemd/` | `~/.config/homelab/compose/<stack>/` |
| Runs as | your user (rootless), under `systemd --user` | rootful system daemon, or rootless per-user daemon (chosen at install) |
| Starts on boot | quadlet `WantedBy=default.target` + lingering | `restart: unless-stopped` |
| Container metrics | podman-exporter | cAdvisor |
| Image auto-update | `podman auto-update` timer | none — use `./scripts/update.sh` |

Container, volume and network names are the same on both runtimes (`postgresql`, `postgresql-data`, …). That's what lets a switch copy each volume across, lets backups taken on one runtime restore on the other, and keeps `health.sh`, `backup.sh`, `restore.sh`, `migrate.sh`, `update.sh` and `upgrade.sh` the same either way. All four stacks work on both runtimes. In a multi-server setup each server has its own active runtime, and `migrate.sh` can move a stack between servers that use different ones.

## The active runtime

- **Starting runtime.** Setup asks for the runtime before anything else is installed: **Container runtime → Set up runtime** in `./homelab.sh`, or the first **Install a stack**. If one runtime is already installed, it's offered as the default. If both are, you pick one, and the other stays installed but unused until you switch. You can also run `./scripts/setup-podman.sh` or `./scripts/setup-docker.sh` directly; the first one to finish becomes the active runtime.
- **The record.** The active runtime is saved as `RUNTIME=podman|docker` in `~/.config/containers/systemd/.homelab.conf`, next to `DOCKER_MODE=rootful|rootless` (how Docker is set up, whether or not it's active). That record is the only source of truth: nothing guesses the runtime from what's installed. Every script acts on the active runtime through the helpers in `scripts/lib-homelab.sh`, and only `switch-runtime.sh` changes the record. Both runtimes read the same `.env` in that directory; Docker's compose projects reach it through a `.env` symlink.
- **Installing the second runtime.** **Container runtime → Install Podman / Install Docker** appears for whichever one isn't installed. It runs that setup script, which installs the runtime alongside the active one without changing `RUNTIME=`. Docker's mode (rootful or rootless) can't be changed while it's installed; remove it and install it again.
- **Header.** **Runtime** lists both: the active one first, with a colored dot and `(in use)`, then the other, e.g. `● Podman 4.9.3 (in use) · Docker 27.3.1 rootful`, or `· Docker not installed`. When the row is too narrow, it drops the Docker mode first, then the patch version, and finally shortens `Docker not installed` to `no Docker`. **Checks** and **Services** only describe the active runtime. Before setup the Runtime row is empty.
- **When the record and the server disagree** (for example `RUNTIME=podman` but Podman isn't installed), the header and **Checks** show an error with the fix, and stack scripts stop. The record is never changed automatically. Reinstall the runtime with its setup script, or, if the other one is installed, make it active (**Make the other runtime active**, or `./scripts/switch-runtime.sh --activate docker`).
- **`podman-docker`.** Podman's `podman-docker` package provides a `docker` command; it isn't treated as Docker. `setup-docker.sh` stops while it's installed instead of removing it, because it belongs to Podman.

## Switching the active runtime

**Container runtime → Switch active runtime** (shown while both runtimes are installed), or:

```bash
./scripts/switch-runtime.sh            # asks: copy the data, or start fresh
./scripts/switch-runtime.sh --fresh    # start the stacks on the new runtime with empty data
./scripts/switch-runtime.sh --rollback # roll back a switch that was interrupted
```

Nothing changes until you confirm. First it checks that both runtimes are reachable and the new one is fully set up (daemon, compose plugin, lingering). Then it lists the stacks installed on the current runtime and what will happen to them, asks whether to **copy their data** (recommended) or **start fresh**, and asks you to type `SWITCH`. Then:

1. **Back up** any volumes the new runtime already has from an earlier switch, to `~/.local/state/homelab/switch/<timestamp>/`, before anything overwrites them.
2. **Stop the stacks on the old runtime.** Nothing there is deleted. Under Podman, the services are stopped and their quadlet files are moved to `~/.config/homelab/parked/podman/<stack>/`, so they don't start at boot; the volumes stay. Under Docker, `docker compose stop` stops the containers; they and their volumes stay, and `unless-stopped` keeps them down after a reboot. Only one runtime's stacks run at a time, so ports such as 8443, 9090 and 3000 never clash, and the script checks that they're free before going on.
3. **Make the new runtime active** (`RUNTIME=` in `.homelab.conf`).
4. **Install the same stacks** on it with their normal install scripts.
5. **Copy the data:** each stack is stopped on the new runtime, every volume is streamed from the old runtime into the same-named volume on the new one through helper containers (the same way `migrate.sh` moves volumes between servers, preserving in-container ownership), and the stack is started again. With **start fresh**, this step is skipped, and volumes the new runtime already had are emptied (after the backup in step 1).
6. **Check** that every service is running and passes its health check (up to 3 minutes; a service that's still starting by then gives a warning, not a failure).

**If any step fails, or you press Ctrl+C, it rolls back:** the stacks on the new runtime are stopped (their volumes are kept), the old runtime is recorded as active again, and its stacks are brought back and checked. A switch that's killed outright (for example by a reboot) leaves a marker (`RUNTIME_SWITCH_IN_PROGRESS` in `~/.config/homelab/install-state`). **Checks** then shows "runtime switch unfinished", and **Container runtime → Roll back unfinished switch** (`./scripts/switch-runtime.sh --rollback`) finishes the rollback. Switching, removing a runtime and Uninstall / Reset are blocked until it's done.

Every step, and its output, is logged to `~/.local/state/homelab/logs/switch-<from>-to-<to>-<timestamp>.log`.

**What's left on the old runtime.** The stacks you moved stay there, stopped, with their containers (Docker) and volumes, so the data you had before the switch is still there. Switching back copies the current data over them again (backing up the old copy first). To free the space, remove that runtime (below), or use **Uninstall / Reset**, which removes them too.

**Stacks that only work on one runtime.** A stack can be limited to one runtime in `STACK_RUNTIMES` in `scripts/lib-homelab.sh`. While such a stack is installed, switching away from its runtime is blocked. None of the current stacks has a limit.

## Scripts

| Script | What it does |
|---|---|
| `./scripts/setup-podman.sh` | Install and configure Podman. It becomes the active runtime if none is set up yet |
| `./scripts/setup-docker.sh [--mode rootful\|rootless]` | Install Docker Engine from Docker's apt repo. It becomes the active runtime if none is set up yet |
| `./scripts/switch-runtime.sh [--fresh\|--rollback\|--activate <rt>]` | Switch the active runtime and move the stacks (**Switch active runtime**) |
| `./scripts/update-runtime.sh [--runtime podman\|docker]` | Update an installed runtime's packages (the active one by default), or pin a Docker version |
| `./scripts/uninstall-runtime.sh [--runtime <rt>] [--dry-run\|--verify]` | Completely remove a runtime and verify nothing is left (**Remove runtime**) |
| `./scripts/upgrade-os.sh [--lts\|--latest]` | Upgrade Ubuntu (also how you get a newer Podman) |

All of them are also in the **Container runtime** section and under **Upgrade Ubuntu release** in `./homelab.sh`.

The setup scripts record what they change on the host (whether they enabled lingering, created the `docker` group or added you to it, wrote the rootless AppArmor profile, added subuid/subgid ranges) in `~/.config/homelab/install-state`, so an uninstall undoes only what the project did.

## Removing a runtime

```bash
./scripts/uninstall-runtime.sh --dry-run                # list what would go
./scripts/uninstall-runtime.sh [--runtime podman|docker] # remove it
./scripts/uninstall-runtime.sh --verify                  # just run the checks
```

In the menu this is **Remove runtime**. With both runtimes installed it asks which one to remove.

- **The inactive runtime** can be removed at any time (except during an unfinished switch). Stacks an earlier switch left stopped on it are deleted with it, together with their volumes. The summary names them first. The active runtime's stacks aren't touched.
- **The active runtime** can't be removed while stacks are installed on it. Switch them to the other runtime first, or remove them with **Uninstall / Reset**. Once it's removed and verified, `RUNTIME=` is cleared. If the other runtime is installed, the menu asks whether to make it the active one (`./scripts/switch-runtime.sh --activate <rt>`), and offers to start any stacks an earlier switch left stopped there. If you say no, or nothing else is installed, the menu restarts in the pre-setup state and offers **Set up runtime**.

It shows the plan (the same list `--dry-run` prints), asks you to type the runtime's name (`podman` or `docker`), and runs these steps, logging every action to `~/.local/state/homelab/logs/`:

1. **Stop everything:** all containers and pods, `podman system reset --force` or `docker system prune -a --volumes`, and the runtime's system and user units (`podman.socket`, `podman-auto-update.timer`, `docker.service`, `docker.socket`, `containerd.service`, the rootless user daemon).
2. **Purge packages** with `apt-get purge` (Podman: podman, buildah, skopeo, conmon, containers-common, netavark, aardvark-dns, slirp4netns, passt, fuse-overlayfs, crun, ...; Docker: docker-ce, docker-ce-cli, containerd.io, the buildx/compose plugins, rootless extras, and Ubuntu's docker.io/containerd/runc). A package is kept if purging it would also remove something else, such as the other runtime. Then autoremove, limited to packages this runtime pulled in. Packages that were already orphaned are left alone, and core system packages (apparmor, git, openssh, systemd, python3, ...) are marked manually installed rather than removed.
3. **Remove leftover files.** Podman: `/var/lib/containers`, `/etc/containers`, `/run/containers`, `~/.local/share/containers`, `~/.config/containers`, `~/.cache/containers`, and the parked quadlets in `~/.config/homelab/parked/podman`. Docker: `/var/lib/docker`, `/var/lib/containerd`, `/etc/docker`, `~/.docker`, `~/.local/share/docker`, the rootless user unit, Docker's apt source and keyring, and the compose deploy folder. `.env` and `.homelab.conf` are kept. They live in `~/.config/containers/systemd`, so a Podman removal copies them to `~/.local/state/homelab/runtime-removal/` before changing anything and puts them back right after the delete; if the run is interrupted, the next run of any script puts them back. Deleting them is **Uninstall / Reset**'s job.
4. **Undo system changes:** the runtime's network interfaces (`docker0`, `br-…`, `podman0`, `cni-podman*`) and its iptables/ip6tables chains and nftables tables (UFW's are never touched). Lingering is turned off only when the install record shows this project enabled it and the other runtime doesn't need it, and kept otherwise. The AppArmor profile and the `docker` group are removed when the record shows the project created them; with no record, you're asked, and the default is to keep them. `/etc/subuid` and `/etc/subgid` are never touched.
5. **Verify:** `command -v`, dpkg, system and user units, directories, `ip link`, and iptables/nftables each get ✓ or ✗. Only when every check passes is the record updated: `RUNTIME=` is cleared if this was the active runtime, and `DOCKER_MODE=` if it was Docker. If anything is left, the script exits non-zero, keeps the record and marks the removal unfinished (`RUNTIME_REMOVAL_INCOMPLETE` in `~/.config/homelab/install-state`). The menu then keeps showing **Remove runtime**, even once the packages are gone, and **Checks** says to finish it. Running it again is safe: every step skips what's already gone, so on a clean server it changes nothing and the checks still pass.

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
