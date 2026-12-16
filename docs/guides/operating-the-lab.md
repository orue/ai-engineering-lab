# Operating the lab

For anyone running a lab after the first install. What to run for each routine task. Everything is in the menu too. Where a feature hasn't been run on a real server, it says so ([status](status.md)). Commands run on the server, in the repo folder.

## Health

Menu: **Health check**, or:

```bash
./scripts/health.sh
```

It shows each service's state, health and port. The header's **Checks** section names common problems. **View service logs** shows why something stopped; for logs on disk, see [Log management](../LOG-MANAGEMENT.md). The Dashboard shows the same state, refreshed after menu actions, installers, `health.sh` and `update.sh`.

## Update

| You want | Menu | Script |
|---|---|---|
| Repo changes and the pinned images | **Update containers → Update All** | `./scripts/update.sh` |
| The newest image versions | **Upgrade images to the latest versions** | `./scripts/upgrade.sh` |
| Podman or Docker packages | **Container runtime → Update runtime packages** | `./scripts/update-runtime.sh` |
| Ubuntu packages | **Update Ubuntu packages** | |
| The next Ubuntu release | **Upgrade Ubuntu release** (stops stacks, reboots) | `./scripts/upgrade-os.sh` |

Update All runs `git pull --ff-only`, copies each installed stack's definitions and config files, pulls the pinned images and restarts services. A plain `git pull` changes nothing that's running.

A pull can add settings to `.env.example`. Your `.env` isn't touched, so compare the two and copy new variables over ([details](../OPERATIONS-REFERENCE.md#updating)). Update also overwrites deployed config files such as LiteLLM's model list, so edits made only on the server don't last.

**Upgrade** looks up the newest image versions and records them as pins in `~/.config/ai-engineering-lab/image-pins`, outside the repo, so `git pull` never conflicts. If the repo later ships a different tag for an image, your old pin is ignored. PostgreSQL is never upgraded this way, because a new major version can't start on old data ([PostgreSQL](../stacks/postgres.md)). Under Podman, `podman auto-update` can do updates on a timer ([Auto-update](../AUTO-UPDATE.md)).

## Back up and restore

Menu: **Back up now**, **Backup settings & schedule**, **Restore volumes from backup**.

```bash
./scripts/backup.sh
```

```bash
./scripts/restore.sh
```

A backup holds one `.tar.gz` per volume, `postgresql.sql.gz` and `state.tar.gz` (`.env`, server list, image pins). The default folder is `/mnt/backup`. Make sure it exists and has room, or set `BACKUP_DEST` in `.env`. The schedule and the off-site copy over SSH are settings in the same menu ([Backup](../BACKUP.md)).

Backup, restore and the schedule have **not been run on a real server**. Test a restore before you depend on it. Restore replaces current data. A backup doesn't include an external S3 provider's data or anything outside the lab's volumes.

## Switch runtime

Only one runtime runs at a time. To preview a switch:

```bash
./scripts/switch-runtime.sh --dry-run
```

Then use **Switch active runtime** and type `SWITCH`. It stops the stacks on the old runtime (keeping them), installs them on the new one, copies the data and checks every service. It rolls back if something fails. Not verified on a real server. What doesn't carry over is in [Container runtime](../CONTAINER-RUNTIME.md#switching-the-active-runtime). `./scripts/runtime-status.sh` shows both runtimes and exits 1 if both run containers.

## Several servers

Menu: **Set up multi-server mode**, **Migrate a stack to another server**, **Add, remove or check servers**, **Sync server list**. Each server keeps a copy of the server list, with no primary. Any change first asks the others for their copy and refuses if one is newer. The server scan proposes where stacks go and offers firewall rules between servers. The Monitoring agent runs on every server.

Not verified on two real servers. Read [Multi-server](../MULTI-SERVER.md) and [Known limits](production-limits.md) first.

## Remove things

| You want | Menu | Notes |
|---|---|---|
| One stack, keep its data | **Remove a stack → Keep data** | Volumes and images stay. A reinstall finds them |
| One stack and its data | **Remove a stack → Delete everything** | Deletes volumes and images. Never drops databases inside PostgreSQL |
| See what a reset would remove | **Uninstall / Reset → Preview** | `./scripts/reset.sh --dry-run`. Changes nothing |
| Everything the lab made | **Uninstall / Reset** | You type `RESET`. Keeps runtimes and backups |
| Old deployments | **Remove leftovers** | `./scripts/reset.sh --leftovers`. Asks per volume |
| A runtime | **Remove runtime** | Deletes all of that runtime's containers and data, including ones the lab didn't make |

Run Preview first. It's read-only.

Something wrong? See [Troubleshooting](troubleshooting.md).
