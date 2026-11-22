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
| `./scripts/upgrade-os.sh [--lts\|--latest]` | Upgrade Ubuntu (also how you get a newer Podman) |

All of them are also under **Container runtime** and **Upgrade Ubuntu** in `./scripts/install.sh`.

## Switching runtimes

```bash
./scripts/switch-runtime.sh --to docker       # or --to podman
```

It runs these steps:

1. Backs up the volumes of every installed stack to `$BACKUP_DEST/homelab-containers/switch-<timestamp>/`. The default `BACKUP_DEST` is `/mnt/backup`. If that doesn't exist, the script asks for another directory.
2. Removes all homelab stacks (`reset.sh --yes --keep-settings`).
3. Uninstalls the old runtime:
   - **Podman:** `podman system reset` (deletes all Podman data), then purges the packages.
   - **Docker:** purges the packages, removes Docker's apt source and key, and takes you out of the docker group. It asks whether to delete `/var/lib/docker`.
4. Installs the new runtime.
5. Reinstalls the same stacks and restores their data.

Options:

| Option | Effect |
|---|---|
| `--mode rootless` | Use rootless Docker (otherwise the script asks) |
| `--keep-old` | Leave the old runtime installed. Remove it later from the menu. |
| `--no-backup` | Skip the backup. Stack data is **lost**. |
| `--yes` | Don't ask questions |
| `--purge-data` | Delete Docker's data dir without asking |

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
