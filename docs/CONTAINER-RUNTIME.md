# Container Runtime: Docker

The lab runs on Docker Compose, rootful or rootless. Every stack is a compose project in `compose/<stack>/compose.yaml`, deployed to `~/.config/ai-engineering-lab/compose/<stack>/` and run as the project `<stack>`. Container, volume and network names are prefixed `ailab-` (`ailab-postgres`, `ailab-postgres-data`, …), which is what lets `health.sh`, `backup.sh`, `restore.sh`, `migrate.sh`, `update.sh` and `upgrade.sh` find them.

| | Rootful | Rootless |
|---|---|---|
| Daemon | System `docker.service` | Per-user `docker.service` under `systemd --user` |
| Runs containers as | root (a daemon only trusted users should control) | your user |
| Starts on boot | With the system | With lingering (`loginctl enable-linger`, turned on by setup) |
| Containers on boot | Docker restarts them by `restart: unless-stopped` | the same |
| UFW | Doesn't filter published ports (see [Docker and UFW](#docker-and-ufw)) | Filters them |

After a reboot Docker restarts the containers by their restart policy. There is no ordering between stacks. In a multi-server setup each server has its own Docker, and `migrate.sh` moves a stack between them.

## Setting up Docker

**Container runtime → Set up Docker** in `./ai-engineering-lab.sh` (shown before a runtime is recorded, or when the recorded Docker is missing), the first **Install a stack**, or directly:

```bash
./scripts/setup-docker.sh [--mode rootful|rootless] [--yes]
```

It installs Docker Engine and the compose plugin from Docker's apt repository, asks for the mode unless you pass `--mode`, and records `RUNTIME=docker` and `DOCKER_MODE=rootful|rootless` in `~/.config/containers/systemd/.ai-engineering-lab.conf`. Re-running it keeps the recorded mode; to change between rootful and rootless, remove Docker and set it up again. Before installing, it removes any conflicting packages it finds (`docker.io`, `docker-compose`, `docker-compose-v2`, `docker-doc`, `containerd`, `runc` and `podman-docker`, whose fake `docker` command conflicts with Docker's own) with `apt-get remove -y`, without asking first.

The setup script records what it changes on the host (whether it enabled lingering, created the `docker` group or added you to it, wrote the rootless AppArmor profile, added subuid/subgid ranges) in `~/.config/ai-engineering-lab/install-state`, so removing Docker undoes only what the project did.

## The record

`RUNTIME=docker` in `.ai-engineering-lab.conf` says the lab has a runtime. Nothing guesses it from what's installed. Every script goes through the helpers in `scripts/lib-ai-engineering-lab.sh` (`engine`, `compose_cmd`, `service_ctl`, …), which also set `DOCKER_HOST` for rootless Docker and use `sudo docker` for rootful Docker until your login has the `docker` group.

Settings stay in `~/.config/containers/systemd/`, next to the conf, for existing servers, despite the name: `.env` there is read by every compose project through a `.env` symlink.

When the record and the server disagree (`RUNTIME=docker` but Docker isn't installed), the header and **Checks** show the problem and its fix, and stack scripts stop. Reinstall with `setup-docker.sh`.

## Checking Docker

**Container runtime → Check / repair runtime**, or `./scripts/setup-docker.sh` again. It checks the daemon, the compose plugin and lingering (rootless) and fixes what's missing. Every stack install also checks first that Docker is installed and answering, and stops when a port the stack publishes is already taken. If Docker isn't running, it offers to start it and enable it at boot; without a terminal it fails, unless `AI_ENGINEERING_LAB_ASSUME_YES=1` is set. It warns when `DOCKER_HOST` is set to something the lab didn't set.

The scripts that delete, back up, restore or migrate stacks (`reset.sh`, `uninstall-runtime.sh`, `destroy.sh`, `start-fresh.sh`, `backup.sh`, `restore.sh`, `migrate.sh`) and `servers.sh --probe` ignore `DOCKER_HOST`, Docker contexts and `DOCKER_TLS*`. They always use the lab's own socket: the system socket for rootful Docker, the user's rootless socket for rootless.

## Updating Docker

```bash
./scripts/update-runtime.sh [--update] [--yes]
```

In the menu, **Container runtime → Update runtime packages**.

- **Update** upgrades only Docker's packages to the latest stable from Docker's repo. It shows installed → new versions first, then restarts Docker and the running stacks and runs `health.sh`.
- **Install a specific Docker version** lets you pick a `docker-ce` version and optionally hold it there with `apt-mark hold`.

Container images are separate: `./scripts/update.sh` re-pulls the pinned versions and `./scripts/upgrade.sh` looks up the newest. Nothing updates images by itself.

## Removing Docker

```bash
./scripts/uninstall-runtime.sh --dry-run    # list what would go
./scripts/uninstall-runtime.sh              # remove it
./scripts/uninstall-runtime.sh --verify     # just run the checks
```

In the menu this is **Remove runtime**. It can't run while stacks are installed: remove them first with **Uninstall / Reset** and back up anything you want to keep. Once Docker is removed and verified, `RUNTIME=` is cleared, and the menu restarts in the pre-setup state and offers **Set up Docker**.

It shows the plan (the same list `--dry-run` prints), asks you to type `docker`, and runs these steps, logging every action to `~/.local/state/ai-engineering-lab/logs/`:

1. **Stop everything:** all containers, `docker system prune -a --volumes`, and Docker's units (`docker.service`, `docker.socket`, `containerd.service`, or the rootless user daemon).
2. **Purge packages** with `apt-get purge` (docker-ce, docker-ce-cli, containerd.io, the buildx/compose plugins, rootless extras, and Ubuntu's docker.io/containerd/runc). A package is kept if purging it would also remove something else. Then autoremove, limited to packages Docker pulled in. Packages that were already orphaned are left alone, and core system packages (apparmor, git, openssh, systemd, python3, ...) are marked manually installed rather than removed.
3. **Remove leftover files:** `/var/lib/docker`, `/var/lib/containerd`, `/etc/docker`, `~/.docker`, `~/.local/share/docker`, the rootless user unit, Docker's apt source and keyring, and the compose deploy folder. `.env` and `.ai-engineering-lab.conf` are kept: they live in `~/.config/containers/systemd`, so the script copies them to a stash before changing anything and puts them back right after; if the run is interrupted, the next run of any script puts them back. Deleting them is **Uninstall / Reset**'s job.
4. **Undo system changes:** Docker's network interfaces (`docker0`, `br-…`) and its iptables/ip6tables chains and nftables tables (UFW's are never touched). Lingering is turned off only when the install record shows this project enabled it. The AppArmor profile and the `docker` group are removed when the record shows the project created them; with no record, you're asked, and the default is to keep them. `/etc/subuid` and `/etc/subgid` are never touched.
5. **Verify:** `command -v`, dpkg, system and user units, directories, `ip link`, and iptables/nftables each get ✓ or ✗. Only when every check passes is `RUNTIME=` (and `DOCKER_MODE=`) cleared. If anything is left, the script exits non-zero, keeps the record and marks the removal unfinished (`RUNTIME_REMOVAL_INCOMPLETE` in `~/.config/ai-engineering-lab/install-state`). The menu then keeps showing **Remove runtime**, even once the packages are gone, and **Checks** says to finish it. Running it again is safe: every step skips what's already gone.

> **Warning:** Remove runtime deletes **every** container, image, volume and network of Docker, including ones you created outside this project. Back up anything you want to keep first.

## Rootful vs rootless Docker

- **Rootful** is Docker's standard setup: a system `docker.service`. You can add yourself to the `docker` group, which effectively gives root on the host. Without the group, the lab scripts run `docker` through `sudo`.
- **Rootless** runs a per-user daemon. `setup-docker.sh` installs `docker-ce-rootless-extras`, sets up subuid/subgid, and adds an AppArmor profile for `rootlesskit`, which Ubuntu 24.04+ requires. It also enables lingering and starts `systemctl --user docker`. The lab scripts set `DOCKER_HOST` themselves. For interactive use, add this to `~/.bashrc`:

  ```bash
  export DOCKER_HOST=unix://$XDG_RUNTIME_DIR/docker.sock
  ```

  Known limits: cAdvisor sees less detail, and containers reach host ports through `host.containers.internal` less reliably than under rootful Docker.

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
2. Updates Docker.
3. Closes port 1022.
4. Restarts the stacks and runs `health.sh`.

With `--latest`, the script tells you when another release is available after that, so you can upgrade again.

## Docker and UFW

UFW doesn't filter ports that **rootful** Docker publishes. Docker writes its own iptables rules, and traffic to a published port takes them before UFW's rules are consulted, so `ufw deny 5432` doesn't stop it. Rootless Docker publishes ports as an ordinary user process, which UFW does filter. See [Docker's notes on UFW](https://docs.docker.com/engine/network/packet-filtering-firewalls/#docker-and-ufw).

Under rootful Docker:

- **Publish only what must be reachable, and bind it to an address.** In a compose file, `"127.0.0.1:5432:5432"` makes a port reachable only from the server itself, and `"192.168.1.10:5432:5432"` only on that interface. The lab's compose files publish on all interfaces (`"5432:5432"`). To narrow that down, use **Network access** (`./scripts/network-access.sh`), which rewrites the ports of every deployed stack and keeps the choice when you reinstall. Don't edit the deployed `compose.yaml` by hand: `./scripts/update.sh` and reinstalling overwrite it.
- **Use the `DOCKER-USER` chain** for firewall rules Docker must respect. Docker sends forwarded traffic through it first and never changes it. For example, to allow PostgreSQL only from the LAN:

  ```bash
  sudo iptables -I DOCKER-USER -p tcp -m conntrack --ctorigdstport 5432 --ctdir ORIGINAL ! -s 192.168.1.0/24 -j DROP
  ```

  Rules added this way don't survive a reboot unless you save them (for example with `iptables-persistent`). The lab never adds them for you.
- **Prefer one entry point.** Reach the web services through SSH tunnels or a VPN ([REMOTE-ACCESS.md](REMOTE-ACCESS.md)) rather than opening each port.

## Servers that ran Podman

Podman is no longer supported. A server whose `.ai-engineering-lab.conf` still says `RUNTIME=podman` shows "Podman is no longer supported" in the header, and the scripts that act on stacks or Docker, or upgrade the OS, stop. `restore.sh --state` keeps the server's own runtime record and drops a Podman one from the backup.

To move it to Docker, use the last commit that has Podman support, `eb1a132`. The current scripts can't do it: they refuse a Podman record, and the old switch needs Docker already installed. **Take a backup first.** This procedure hasn't been tested on a server yet.

1. `git checkout eb1a132` (this leaves a detached HEAD; step 7 returns to the branch).
2. `./scripts/backup.sh`. Keep the backup somewhere other than this server if you can.
3. `./scripts/setup-docker.sh` installs Docker next to Podman. Podman stays the active runtime.
4. `./scripts/switch-runtime.sh` stops the stacks on Podman, installs them on Docker and copies their data over. It stops Podman and disables it at boot, but doesn't uninstall it. If a step fails, it rolls back to Podman.
5. Check that every stack works on Docker (`./scripts/health.sh`).
6. Optional: `./scripts/uninstall-runtime.sh --runtime podman` removes Podman and its data. Do it only after step 5, because it can't be undone.
7. `git checkout main && git pull`, then `./scripts/update.sh`.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| A stack install stops with "Ports ... are already in use" | Something else listens on the port, often a service installed on the host (a system PostgreSQL on 5432) or a container you started by hand | `sudo ss -ltnp 'sport = :5432'` shows who. Stop or move it |
| A stack install says Docker "isn't running" | The daemon was stopped or disabled, for example by hand | Answer yes to start it and enable it at boot, or run the command it prints. In scripts without a terminal, set `AI_ENGINEERING_LAB_ASSUME_YES=1` |
| `permission denied … docker.sock` | Rootful Docker, and your session doesn't have the `docker` group yet | Log out and back in, or use `sudo docker` |
| `docker` commands reach the wrong daemon, or `docker --version` prints "podman" | `DOCKER_HOST` is set to another socket, or `podman-docker` is installed | Remove `DOCKER_HOST` from `~/.bashrc`, `~/.profile` or `/etc/environment`; `sudo apt-get remove podman-docker` |
| Rootless: containers stop when you log out | Lingering is off | `sudo loginctl enable-linger $USER` (or **Check / repair runtime**) |
| Stacks don't come back after a reboot | The daemon isn't enabled at boot | Rootful: `sudo systemctl enable docker`. Rootless: lingering plus `systemctl --user enable docker` |
