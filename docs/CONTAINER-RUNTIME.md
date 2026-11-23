# Container Runtime: Podman or Docker

The lab runs on **one** container runtime per server, either Podman (the default) or Docker. Every stack is defined twice:

| | Podman | Docker |
|---|---|---|
| Definitions | `quadlets/<stack>/` (systemd quadlets) | `compose/<stack>/compose.yaml` |
| Deployed to | `~/.config/containers/systemd/` | `~/.config/homelab/compose/<stack>/` |
| Runs as | your user (rootless), under `systemd --user` | rootful system daemon, or rootless per-user daemon (chosen at install) |
| Starts on boot | quadlet `WantedBy=default.target` + lingering | `restart: unless-stopped` |
| Container metrics | podman-exporter | cAdvisor |
| Image auto-update | `podman auto-update` timer | none — use `./scripts/update.sh` |

Container, volume and network names are the same on both runtimes (`postgresql`, `postgresql-data`, …). Because of that, backups taken on one runtime restore on the other, and `health.sh`, `backup.sh`, `restore.sh`, `migrate.sh`, `update.sh` and `upgrade.sh` work the same either way.

The active runtime is stored as `RUNTIME=podman|docker` (plus `DOCKER_MODE=rootful|rootless`) in `~/.config/containers/systemd/.homelab.conf`. Both runtimes read the same `.env` in that directory. Docker's compose projects reach it through a `.env` symlink.

## Scripts

| Script | What it does |
|---|---|
| `./scripts/setup-podman.sh` | Install and configure Podman; record `RUNTIME=podman` |
| `./scripts/setup-docker.sh [--mode rootful\|rootless]` | Install Docker Engine from Docker's apt repo; record `RUNTIME=docker` |
| `./scripts/switch-runtime.sh [--to docker\|podman]` | Move the lab from one runtime to the other |
| `./scripts/update-runtime.sh` | Update the runtime packages, or pin a Docker version |
| `./scripts/uninstall-runtime.sh --runtime podman\|docker [--dry-run\|--verify]` | Completely remove a runtime and verify nothing is left |
| `./scripts/upgrade-os.sh [--lts\|--latest]` | Upgrade Ubuntu (also how you get a newer Podman) |

All of them are also in the **Container runtime** section and under **Upgrade Ubuntu release** in `./homelab.sh`.

The setup scripts record what they change on the host (whether they enabled lingering, created the `docker` group or added you to it, wrote the rootless AppArmor profile, added subuid/subgid ranges) in `~/.config/homelab/install-state`, so an uninstall undoes only what the project did.

## Uninstalling a runtime

```bash
./scripts/uninstall-runtime.sh --runtime podman --dry-run   # list what would go
./scripts/uninstall-runtime.sh --runtime podman             # remove it
./scripts/uninstall-runtime.sh --runtime podman --verify    # just run the checks
```

It refuses to run while any project stack is still installed on that runtime (run **Uninstall / Reset** first). Then it shows the plan, asks you to type `UNINSTALL PODMAN` (or `UNINSTALL DOCKER`), and runs these steps, logging every action to `~/.local/state/homelab/logs/`:

1. **Stop everything:** all containers and pods, `podman system reset --force` or `docker system prune -a --volumes`, and the runtime's system and user units (`podman.socket`, `podman-auto-update.timer`, `docker.service`, `docker.socket`, `containerd.service`, the rootless user daemon).
2. **Purge packages** with `apt-get purge` (Podman: podman, buildah, skopeo, conmon, containers-common, netavark, aardvark-dns, slirp4netns, passt, fuse-overlayfs, crun, ...; Docker: docker-ce, docker-ce-cli, containerd.io, the buildx/compose plugins, rootless extras, and Ubuntu's docker.io/containerd/runc). A package is kept if purging it would also remove something else, such as the other runtime. Then autoremove, limited to packages this runtime pulled in. Packages that were already orphaned are left alone, and core system packages (apparmor, git, openssh, systemd, python3, ...) are marked manually installed rather than removed.
3. **Remove leftover files.** Podman: `/var/lib/containers`, `/etc/containers`, `/run/containers`, `~/.local/share/containers`, `~/.config/containers`, `~/.cache/containers`. Docker: `/var/lib/docker`, `/var/lib/containerd`, `/etc/docker`, `~/.docker`, `~/.local/share/docker`, the rootless user unit, Docker's apt source and keyring, and the compose deploy folder. Because `.env` and `.homelab.conf` live in `~/.config/containers/systemd`, a Podman uninstall copies them to `~/homelab-runtime-backup-<time>/` first.
4. **Undo system changes:** the runtime's network interfaces (`docker0`, `br-…`, `podman0`, `cni-podman*`) and its iptables/ip6tables chains and nftables tables (UFW's are never touched). Also the AppArmor profile, the `docker` group and lingering, but only when the install record shows the project created them. With no record, you're asked, and the default is to keep them. `/etc/subuid` and `/etc/subgid` are never touched.
5. **Verify:** `command -v`, dpkg, system and user units, directories, `ip link`, and iptables/nftables each get ✓ or ✗. The script exits non-zero if anything is left. Run it again to finish a partial uninstall: every step skips what's already gone, so on a clean server it changes nothing and the checks still pass.

## Switching runtimes

```bash
./scripts/switch-runtime.sh --to docker       # or --to podman
```

It runs these steps:

1. Backs up the volumes of every installed stack to `$BACKUP_DEST/homelab-containers/switch-<timestamp>/`. The default `BACKUP_DEST` is `/mnt/backup`. If that doesn't exist, the script asks for another directory.
2. Removes all homelab stacks (`reset.sh --yes --keep-settings`).
3. Uninstalls the old runtime completely with `uninstall-runtime.sh --yes --keep-settings` (see above). Anything the project can't prove it created is kept.
4. Installs the new runtime.
5. Reinstalls the same stacks and restores their data.

Options:

| Option | Effect |
|---|---|
| `--mode rootless` | Use rootless Docker (otherwise the script asks) |
| `--keep-old` | Leave the old runtime installed. Remove it later from the menu. |
| `--no-backup` | Skip the backup. Stack data is **lost**. |
| `--yes` | Don't ask questions |
| `--purge-data` | No effect: removing a runtime always deletes its data now. Kept so older commands still work. |

`.env`, `.homelab.conf` and your UFW rules are never touched. If a step fails, the script stops and prints where your backup is.

## Rootful vs rootless Docker

- **Rootful** is Docker's standard setup: a system `docker.service`. You can add yourself to the `docker` group, which effectively gives root on the host. Without the group, the lab scripts run `docker` through `sudo`.
- **Rootless** runs a per-user daemon, the same way Podman runs here. `setup-docker.sh` installs `docker-ce-rootless-extras`, sets up subuid/subgid, and adds an AppArmor profile for `rootlesskit`, which Ubuntu 24.04+ requires. It also enables lingering and starts `systemctl --user docker`. The lab scripts set `DOCKER_HOST` themselves. For interactive use, add this to `~/.bashrc`:

  ```bash
  export DOCKER_HOST=unix://$XDG_RUNTIME_DIR/docker.sock
  ```

  Known limits: cAdvisor sees less detail, and containers reach host ports through `host.containers.internal` less reliably than under rootful Docker.

## GPU (Ollama)

Both runtimes use the same NVIDIA CDI device (`nvidia.com/gpu=all`) from `nvidia-ctk cdi generate`. Under Docker, `install-ollama.sh` adds `compose/ollama/compose.gpu.yaml`. That needs Docker 28 or newer, where CDI is enabled by default.

## Updating the runtime

```bash
./scripts/update-runtime.sh
```

- **Update** upgrades only the runtime's packages:
  - Docker: the latest stable from Docker's repo.
  - Podman: the newest build Ubuntu ships for this release.

  It shows installed → new versions first, then restarts the runtime and stacks and runs `health.sh`.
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
2. Updates the runtime.
3. Closes port 1022.
4. Restarts the stacks and runs `health.sh`.

With `--latest`, the script tells you when another release is available after that, so you can upgrade again.
