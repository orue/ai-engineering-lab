# Operating the lab

**For:** engineers and production readers. Learners can use it as a reference after [Getting started](getting-started.md).

This page says what to run for each task and links to the detailed guide. Everything here is also in the menu. Where a feature has not been run on a real server, it says so: see [status](status.md).

Commands run on the server, from the repository folder.

## Check health

Menu: **Health check**. Or:

```bash
./scripts/health.sh
```

It lists each service's state, health check and port. The header's **Checks** section names common problems with a fix. **View service logs** shows why something stopped. For logs on disk and in the journal, see [Log management](../LOG-MANAGEMENT.md).

The Dashboard shows the same state, refreshed after menu actions, installers, `health.sh` and `update.sh`.

## Update

| You want | Menu | Script |
|---|---|---|
| New repo changes and the pinned images | **Update containers → Update All** | `./scripts/update.sh` |
| Newest image versions | **Upgrade images to the latest versions** | `./scripts/upgrade.sh` |
| Podman or Docker packages | **Container runtime → Update runtime packages** | `./scripts/update-runtime.sh` |
| Ubuntu packages | **Update Ubuntu packages** | |
| The next Ubuntu release | **Upgrade Ubuntu release** (destructive: stops stacks, reboots) | `./scripts/upgrade-os.sh` |

**Update All** runs `git pull --ff-only`, copies each installed stack's definitions and config files, pulls the pinned images and restarts the services. Pulling alone changes nothing that is running.

After a `git pull` that adds settings to `.env.example`, your `.env` is not changed. Compare them and copy new variables across. The command is in the [README](../../README.md#updating).

**Config files are overwritten.** Update copies each stack's config files from the repo (for example LiteLLM's model list), so edits made only on the server do not last.

### Update, upgrade and pins

- **Update** uses the versions the repo pins.
- **Upgrade** looks up the newest image versions and records them in `~/.config/ai-engineering-lab/image-pins`, outside the repo, so `git pull` never conflicts. It rewrites only the lab's own deployed files.
- When the repo later ships a different tag for an image, your pin for the old tag is ignored.
- **PostgreSQL is never upgraded** this way. A new major version cannot start on old data. See [PostgreSQL](../stacks/postgres.md).
- Under Podman, `podman auto-update` can do it on a timer: [Auto-update](../AUTO-UPDATE.md).

## Back up and restore

Menu: **Back up now**, **Backup settings & schedule**, **Restore volumes from backup**. Or:

```bash
./scripts/backup.sh
```

```bash
./scripts/restore.sh
```

A backup folder holds one `.tar.gz` per volume, `postgresql.sql.gz` (a SQL dump) and `state.tar.gz` (`.env`, the server list, image pins). The default destination is `/mnt/backup`. Make sure that folder exists and has space, or set `BACKUP_DEST` in `.env`.

A schedule (days and times) and an off-site copy over SSH are settings in the same menu. Details and settings: [Backup](../BACKUP.md).

**Not verified on a real server:** backup, restore and the schedule. Do a test restore before you depend on it. **Restore replaces current data.**

What a backup does not include:
- An external S3 provider's data.
- The databases of other stacks beyond what the PostgreSQL dump captures; it is one dump of the server.
- Anything you keep outside the lab's volumes.

## Switch runtime

Only one runtime runs at a time. To change:

```bash
./scripts/switch-runtime.sh --dry-run
```

Shows the plan and changes nothing. Then use the menu's **Switch active runtime** (you type `SWITCH` to confirm). It stops the stacks on the old runtime (keeping them), installs them on the new one, copies each volume's data and checks every service. It rolls back if something fails. **Not verified on a real server.** Details and what does not carry over: [Container runtime](../CONTAINER-RUNTIME.md#switching-the-active-runtime).

Related: `./scripts/runtime-status.sh` shows both runtimes side by side and exits 1 if both run containers.

## Several servers

Menu: **Configure servers**, **Migrate a stack to another server**, **Add, remove or check servers**, **Sync server list**. One copy of the server list is kept on every server, with no primary. Every change first asks the other servers for their copy and refuses if one is newer. The scan proposes where each stack goes and offers firewall rules between servers.

**Not verified on two real servers.** Read [Multi-server](../MULTI-SERVER.md) and the production limits before you try it.

The Monitoring agent runs on every server and is never moved.

## Remove things

| You want | Menu | Notes |
|---|---|---|
| One stack, keep its data | **Remove a stack → Keep data** | Volumes and images stay. A reinstall picks the data back up |
| One stack and its data | **Remove a stack → Delete everything** | Deletes volumes and images. No script drops databases inside PostgreSQL |
| See what a full reset would remove | **Uninstall / Reset → Preview** | `./scripts/reset.sh --dry-run`. Changes nothing |
| Everything the lab created | **Uninstall / Reset** | You type `RESET`. Keeps the runtimes, backups and anything the lab did not create |
| Old deployments | **Remove leftovers** | `./scripts/reset.sh --leftovers`. Asks per volume |
| A runtime | **Remove runtime** | Deletes **all** of that runtime's containers and data, including ones the lab did not make |

Use **Preview** first. It is read-only.

## When something is wrong

See [Troubleshooting](troubleshooting.md).
