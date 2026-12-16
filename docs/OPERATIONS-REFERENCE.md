# Operations reference

Commands for doing by hand what the menu does. Guided versions: [Operating the lab](guides/operating-the-lab.md) and [Troubleshooting](guides/troubleshooting.md).

## Container Runtime

Podman and Docker can both be installed, but **only one is active**: the one recorded as `RUNTIME=` in `.ai-engineering-lab.conf`, which runs the stacks. The other one is kept stopped and disabled at boot. Running both causes port clashes, firewall conflicts (Docker's rules can cut Podman's containers off the network) and containers that come back on their own after a reboot, and their data doesn't carry over between them.

```bash
./scripts/runtime-status.sh            # both runtimes side by side, and any conflict
./scripts/switch-runtime.sh --dry-run  # what a switch would do
./scripts/switch-runtime.sh            # move the stacks (and their data) to the other runtime
```

Installing and starting stacks checks this first: it stops when the other runtime runs containers or a port is taken, and warns when the other runtime starts at boot, when `docker` is Podman's `podman-docker` shim, or when `DOCKER_HOST` points somewhere unexpected. The policy, switching, what doesn't carry over, moving data by hand and troubleshooting are in [docs/CONTAINER-RUNTIME.md](CONTAINER-RUNTIME.md).

## Managing Services

The menu covers the everyday tasks for both runtimes: **Health check**, **View service logs**, **Restart a service** and **Service URLs**. To do the same by hand, use the commands for your active runtime (shown in the header; `./ai-engineering-lab.sh` → **About / version** also prints it).

Under **Podman** each container is a systemd user service named after it (`ailab-postgres.service`, `ailab-garage.service`, …):

```bash
systemctl --user status ailab-postgres.service      # state
systemctl --user restart ailab-postgres.service     # also: start, stop
journalctl --user -u ailab-postgres.service -f      # follow the logs
systemctl --user list-units 'podman-*' --all    # every container unit
```

Under **Docker** each stack is a compose project named after the stack, deployed to `~/.config/ai-engineering-lab/compose/<stack>/`, and each container has the same name as the Podman service without `.service`:

```bash
docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'   # all containers
docker restart ailab-postgres                                        # also: start, stop
docker logs -f --tail 50 ailab-postgres                              # follow the logs
cd ~/.config/ai-engineering-lab/compose/postgres && docker compose ps     # one stack
```

Rootful Docker needs `sudo docker …` until your login picks up the `docker` group (log out and back in after setup). Rootless Docker needs `DOCKER_HOST` set in your shell; see [docs/CONTAINER-RUNTIME.md](CONTAINER-RUNTIME.md).

## Updating

Changes to this project reach the server with `git pull`, but running services only change when the scripts re-apply them. On the server:

```bash
cd ~/ai-engineering-lab   # your clone
git pull
./ai-engineering-lab.sh              # then: Update containers → Update All
```

**Update All** (`./scripts/update.sh`) pulls the repo again, copies the quadlet or compose files and config files of each installed stack, pulls the pinned image versions and restarts the services. Stacks that aren't installed are skipped.

A `git pull` can add settings to `.env.example`. Your `.env` isn't changed, so compare the two and copy any new variables across:

```bash
diff <(grep -o '^[A-Z_]*=' .env.example | sort) \
     <(grep -o '^[A-Z_]*=' ~/.config/containers/systemd/.env | sort)
```

Lines starting with `<` are in the template but missing from your `.env`.

Other kinds of updates:

| To update | Menu option | Script |
|---|---|---|
| Images to the newest versions, beyond the pinned tags | Upgrade images to the latest versions | `./scripts/upgrade.sh` |
| Podman or Docker packages | Container runtime → Update runtime packages | `./scripts/update-runtime.sh` |
| Ubuntu packages (current release) | Update Ubuntu packages | — |
| Ubuntu release | Upgrade Ubuntu release | `./scripts/upgrade-os.sh` |

`upgrade.sh` pulls `:latest`, reads the actual version from the image's OCI label (falling back to `:latest` when there is none), records it for this server in `~/.config/ai-engineering-lab/image-pins`, updates the deployed quadlet or compose files of the lab's stacks (your own are left alone), restarts the affected services and prunes the old images. Files in the repo are never changed, so `git pull` keeps working, and later installs and updates use the recorded versions until the repo ships a different tag.

PostgreSQL is the exception: a new major version can't start on the existing data, so it stays on the repo's `postgres:17` and gets minor releases through **Update containers**. Earlier versions of `upgrade.sh` moved it to `postgres:latest`; `upgrade.sh`, `update.sh` and a stack install remove that saved version and put `postgres:17` back.

Under Podman, images can also be updated automatically with `podman auto-update`; see [docs/AUTO-UPDATE.md](AUTO-UPDATE.md).

## Backup and Restore

```bash
./scripts/backup.sh                    # save stack volumes as .tar.gz archives
./scripts/restore.sh                   # replace a stack's data with a backup
./scripts/restore.sh --state           # put back only .env, the server list and image pins
./scripts/backup-schedule.sh enable    # run backups on a schedule (days and times are settings)
```

All of it is in the menu (**Back up now**, **Backup settings & schedule**, **Restore volumes from backup**), and every option, including the schedule and an off-site copy over SSH, is set there. See [docs/BACKUP.md](BACKUP.md) for the settings, the off-site copy and recovering a lost server. Backups go to `/mnt/backup` by default; set `BACKUP_DEST=` in `~/.config/containers/systemd/.env` to change it (or `BACKUP_DEST=…` in the environment for one run); `restore.sh --from <dir>` restores a specific backup. They work with either runtime.

- A backup also holds `postgresql.sql.gz` (a SQL dump, because a volume copied while the database runs may not restore cleanly) and `state.tar.gz` (`.env`, the server registry, image pins; mode 600). Both can be turned off.
- A backup is saved only if the whole run succeeds. It fails, saving nothing and removing nothing, when the runtime can't be queried, an archive can't be written or no volume is found.
- The newest 7 are kept (`MAX_BACKUPS`, 1 or more). Only folders named `YYYYMMDD-HHMMSS` that hold a backup are counted and removed; anything else in the backup directory, including backups made with a `TIMESTAMP` of another form, is left alone. A single-stack backup counts as one too.
- A run that was killed outright (power loss, `kill -9`) can leave a hidden `.partial-*` folder in the backup directory. Restore ignores it; delete it by hand.
- Before touching a stack, restore reads its archives through. If one is damaged, that stack isn't stopped or changed. If a volume fails to restore after that, the others are still restored, the services are restarted, and the script ends in error naming it. Run the restore again once the cause is fixed.

## Firewall

Open or close the stack ports in UFW with the menu's **Firewall (UFW)** option or:

```bash
./scripts/ufw-setup.sh
```

The rules it adds are tagged `ai-engineering-lab:`, so **Uninstall / Reset** can find and remove them. Under rootful Docker, UFW doesn't filter published ports; see [Security Notes](SECURITY-NOTES.md).

## Networking

- **Multi-server deployment** — spread stacks across servers, cross-server setup: [docs/MULTI-SERVER.md](MULTI-SERVER.md)
- **Same LAN** — access services directly from your Mac: [docs/LAN-ACCESS.md](LAN-ACCESS.md)
- **Remote access** — SSH tunnels or VPN from outside your network: [docs/REMOTE-ACCESS.md](REMOTE-ACCESS.md)
- **Container networking** — how containers talk to each other within and across stacks: [docs/CONTAINER-NETWORKING.md](CONTAINER-NETWORKING.md)
## Troubleshooting

Start with the menu: the header's **Checks** section names most problems with a fix, **Health check** shows each service's state and health, and **View service logs** shows why a service stopped.

### Container won't start

Podman:

```bash
systemctl --user status <service>
journalctl --user -u <service> --no-pager -n 50
/usr/libexec/podman/quadlet --dryrun --user      # check quadlet syntax
```

Docker:

```bash
cd ~/.config/ai-engineering-lab/compose/<stack>
docker compose ps -a
docker compose logs --tail 50
docker compose config -q                         # check the compose file
```

### Permission denied errors

Podman and rootless Docker:

```bash
loginctl show-user $USER | grep Linger           # should show Linger=yes
grep $USER /etc/subuid /etc/subgid               # subordinate IDs must exist
```

Rootful Docker: `permission denied … docker.sock` means your session doesn't have the `docker` group yet. Log out and back in, or use `sudo docker`.

### Runtime not responding

```bash
systemctl --user enable --now podman.socket      # Podman socket
systemctl --user status docker                   # rootless Docker daemon
sudo systemctl status docker                     # rootful Docker daemon
```

### Port already in use

```bash
sudo ss -tlnp 'sport = :<port>'                  # what's using the port
./scripts/runtime-status.sh                      # is it the other container runtime?
```

### Logs growing too large

See [docs/LOG-MANAGEMENT.md](LOG-MANAGEMENT.md) for viewing, cleaning, and limiting journal log growth.

## Uninstalling

1. **Preview** what would be removed, without changing anything:

   ```bash
   ./scripts/reset.sh --dry-run
   ```

2. **Remove the lab** with the menu's **Uninstall / Reset** or `./scripts/reset.sh`. It removes everything this project created: services, containers, quadlet and compose files, config files, volumes, networks and images, including stacks a runtime switch left stopped. It asks before deleting the `ai-engineering-lab:` firewall rules and your settings (`.env`, `.ai-engineering-lab.conf`), and backs those up first. It keeps the runtimes, gum, lingering and your backups, and never prunes: unused networks and dangling images it can't tie to the lab stay. If the active runtime is installed but not answering, it removes nothing and says why. If the inactive one can't be started or queried, it removes the rest, says what it couldn't check and ends in error; fix that and run it again. `--full` also wipes **all** of the runtime's data, not only the lab's.

3. **Remove a runtime** (optional) with **Container runtime → Remove runtime** or `./scripts/uninstall-runtime.sh` (`--dry-run` to preview). This deletes **every** container, image and volume of that runtime, including ones this project didn't create, and undoes the system changes the setup scripts made.

