# Operations reference

Commands for doing by hand what the menu does. Guided versions: [Operating the lab](guides/operating-the-lab.md) and [Troubleshooting](guides/troubleshooting.md).

## Container Runtime

Docker is the only runtime. It can be rootful (a system daemon) or rootless (a per-user daemon); the choice is made at setup and recorded as `DOCKER_MODE=` in `.ai-engineering-lab.conf`, next to `RUNTIME=docker`.

```bash
./scripts/setup-docker.sh [--mode rootful|rootless]   # install and set up Docker
./scripts/update-runtime.sh                           # update Docker's packages, or pin a version
./scripts/uninstall-runtime.sh --dry-run              # what removing Docker would delete
```

Installing and starting stacks checks first that Docker is installed and answering, and stops when a port the stack publishes is already taken. Setup, checking, updating, removing and troubleshooting are in [docs/CONTAINER-RUNTIME.md](CONTAINER-RUNTIME.md).

## Managing Services

The menu covers the everyday tasks: **Health check**, **View service logs**, **Restart a service** and **Service URLs**. To do the same by hand, use Docker. Each stack is a compose project named after the stack, deployed to `~/.config/ai-engineering-lab/compose/<stack>/`, and each container is named `ailab-<service>`:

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

**Update All** (`./scripts/update.sh`) pulls the repo again, copies the compose files and config files of each installed stack, pulls the pinned image versions and restarts the services. Stacks that aren't installed are skipped.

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
| Docker packages | Container runtime → Update runtime packages | `./scripts/update-runtime.sh` |
| Ubuntu packages (current release) | Update Ubuntu packages | — |
| Ubuntu release | Upgrade Ubuntu release | `./scripts/upgrade-os.sh` |

`upgrade.sh` pulls `:latest`, reads the actual version from the image's OCI label (falling back to `:latest` when there is none), records it for this server in `~/.config/ai-engineering-lab/image-pins`, updates the deployed compose files of the lab's stacks (your own are left alone), restarts the affected services and prunes the old images. Files in the repo are never changed, so `git pull` keeps working, and later installs and updates use the recorded versions until the repo ships a different tag.

PostgreSQL is the exception: a new major version can't start on the existing data, so it stays on the repo's `postgres:17` and gets minor releases through **Update containers**. Earlier versions of `upgrade.sh` moved it to `postgres:latest`; `upgrade.sh`, `update.sh` and a stack install remove that saved version and put `postgres:17` back.

Images are never updated automatically: run `./scripts/update.sh` (or **Update containers**) to pull the pinned versions, and `./scripts/upgrade.sh` for the newest.

## Backup and Restore

```bash
./scripts/backup.sh                    # save stack volumes as .tar.gz archives
./scripts/restore.sh                   # replace a stack's data with a backup
./scripts/restore.sh --state           # put back only .env, the server list and image pins
./scripts/backup-schedule.sh enable    # run backups on a schedule (days and times are settings)
```

All of it is in the menu (**Back up now**, **Backup settings & schedule**, **Restore volumes from backup**), and every option, including the schedule and an off-site copy over SSH, is set there. See [docs/BACKUP.md](BACKUP.md) for the settings, the off-site copy and recovering a lost server. Backups go to `/mnt/backup` by default; set `BACKUP_DEST=` in `~/.config/containers/systemd/.env` to change it (or `BACKUP_DEST=…` in the environment for one run); `restore.sh --from <dir>` restores a specific backup. Archives keep the ownership of files inside the container, so they restore on rootful or rootless Docker.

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

```bash
cd ~/.config/ai-engineering-lab/compose/<stack>
docker compose ps -a
docker compose logs --tail 50
docker compose config -q                         # check the compose file
```

### Permission denied errors

Rootless Docker:

```bash
loginctl show-user $USER | grep Linger           # should show Linger=yes
grep $USER /etc/subuid /etc/subgid               # subordinate IDs must exist
```

Rootful Docker: `permission denied … docker.sock` means your session doesn't have the `docker` group yet. Log out and back in, or use `sudo docker`.

### Runtime not responding

```bash
systemctl --user status docker                   # rootless Docker daemon
sudo systemctl status docker                     # rootful Docker daemon
```

### Port already in use

```bash
sudo ss -tlnp 'sport = :<port>'                  # what's using the port
docker ps --format '{{.Names}}\t{{.Ports}}'      # is it one of the lab's containers?
```

### Logs growing too large

See [docs/LOG-MANAGEMENT.md](LOG-MANAGEMENT.md) for viewing, cleaning, and limiting journal log growth.

## Uninstalling

1. **Preview** what would be removed, without changing anything:

   ```bash
   ./scripts/reset.sh --dry-run
   ```

2. **Remove the lab** with the menu's **Uninstall / Reset** or `./scripts/reset.sh`. It removes everything this project created: containers, compose files, config files, volumes, networks and images. It asks before deleting the `ai-engineering-lab:` firewall rules and your settings (`.env`, `.ai-engineering-lab.conf`), and backs those up first. It keeps Docker, gum, lingering and your backups, and prunes nothing unless `--full` is given: without it, unused networks and dangling images it can't tie to the lab stay. If Docker is installed but not answering, it removes nothing and says why. `--full` also wipes **all** of Docker's data, not only the lab's.

3. **Remove Docker** (optional) with **Container runtime → Remove runtime** or `./scripts/uninstall-runtime.sh` (`--dry-run` to preview). This deletes **every** container, image and volume of Docker, including ones this project didn't create, and undoes the system changes the setup scripts made.

