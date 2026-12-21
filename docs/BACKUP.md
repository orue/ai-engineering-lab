# Backup and Recovery

What the lab saves, how to run it on a schedule, how to keep a copy off the server, and how to rebuild after losing it. Everything below can be changed in the menu: **Backup settings & schedule**.

## What a backup holds

One folder per run, `<BACKUP_DEST>/ai-engineering-lab/YYYYMMDD-HHMMSS/`:

| File | What it is |
|---|---|
| `<volume>.tar.gz` | One archive per volume of the stacks that are installed. |
| `postgresql.sql.gz` | A SQL dump (`pg_dumpall`) of the running database. A volume copied while the database runs may not restore cleanly; the dump always does. |
| `state.tar.gz` | `.env`, `.ai-engineering-lab.conf`, the server registry and the image pins, mode 600. Without them a new server can't tell who it is or which versions it ran. |

Not saved, because they come back from the repo or the installers: compose files, images, firewall rules, the OS and Docker's packages.

A run is all-or-nothing: it is saved only when every archive succeeded, and the oldest backups beyond the limit are removed only after that.

## Settings

All of them are in `~/.config/containers/systemd/.env` (the menu writes them there). An environment variable of the same name overrides one for a single run.

| Setting | Default | Meaning |
|---|---|---|
| `BACKUP_DEST` | `/mnt/backup` | Where backups go. A full path, or `~/…`. |
| `MAX_BACKUPS` | `7` | How many backups to keep, here and off-site. |
| `BACKUP_STACKS` | all | Comma-separated stacks a scheduled run covers (`postgres,llm`). |
| `BACKUP_STATE` | `yes` | Also save `state.tar.gz`. |
| `BACKUP_PG_DUMP` | `yes` | Also save the SQL dump (only when PostgreSQL is backed up and running). |
| `BACKUP_DAYS` | `daily` | `daily`, or days like `Mon,Wed,Fri`. |
| `BACKUP_TIMES` | `03:00` | 24-hour times, comma-separated (up to 6): `03:00,15:30`. |
| `BACKUP_REMOTE` | none | `user@host:/path`: copy every backup there. |

## Running on a schedule

Menu: **Backup settings & schedule → Schedule — turn on**, or:

```bash
./scripts/backup-schedule.sh enable     # install and start the timer
./scripts/backup-schedule.sh apply      # after changing the days or times by hand
./scripts/backup-schedule.sh status     # next run and the last result
./scripts/backup-schedule.sh disable
```

It is a systemd user timer (`ai-engineering-lab-backup.timer`) that runs `backup.sh --scheduled`: the stacks in `BACKUP_STACKS`, no questions, one backup at a time. It starts up to 5 minutes late at random, and a run missed while the server was off happens at the next boot. The timer only runs while you're logged out if lingering is on (`sudo loginctl enable-linger $USER`, which the setup scripts already do).

Each run records its result. The menu header's Checks line shows `backup 5h ago`, and turns into a warning when the last run failed, or when there has been no good backup for 3 days (10 when the timer isn't daily). A failed run also leaves the unit failed: `systemctl --user status ai-engineering-lab-backup.service`, `journalctl --user -u ai-engineering-lab-backup`.

With rootful Docker, `sudo` can't ask for a password in a timer. Scheduled backups then need your user in the `docker` group (it applies after a reboot or `sudo systemctl restart user@$(id -u)`, which restarts your systemd user manager) or passwordless sudo for docker; or use rootless Docker. Otherwise they stop, the menu header shows `last backup failed`, and `./scripts/backup-schedule.sh status` (or `journalctl --user -u ai-engineering-lab-backup`) shows the reason.

## Keeping a copy off the server

Set `BACKUP_REMOTE=user@host:/path` (menu: **Off-site copy**). After each successful local backup, `backup.sh` copies the new folder to `host:/path/ai-engineering-lab/` with `rsync` over SSH, then removes that machine's oldest backups beyond `MAX_BACKUPS`. Only folders named like a backup are touched there.

- **Needs:** `rsync` on both machines, and key-based SSH from this server to the other one. The menu's **Set up SSH access** makes a key and runs `ssh-copy-id` for you. A different port or key goes in `~/.ssh/config`.
- **Check it:** **Test the connection** (`./scripts/backup.sh --test-remote`) logs in, makes the folder and checks it is writable. **Send the newest backup now** (`./scripts/backup.sh --push`) copies the latest one.
- **If the copy fails,** the local backup stays, the run exits with an error and the header warns. Nothing on the remote is removed.
- **Secrets:** the archives hold your databases, and `state.tar.gz` holds `.env`. Copy them only to machines you trust, or put an encrypted disk or volume under the remote path. The lab doesn't encrypt backups.
- **Same disk is not a backup.** A destination on the same disk as the data (for example a folder in your home directory) protects against a mistake, not a failed disk.

## Disaster recovery

For a new server, or a rebuilt one, after the old one is gone. You need a backup folder (from `BACKUP_DEST` or the off-site copy).

1. **Install Ubuntu** and the same user, clone the repo, `git pull`.
2. **Set up Docker:** `./scripts/setup-docker.sh`.
3. **Put the backup folder where restore can find it:** copy it into `<BACKUP_DEST>/ai-engineering-lab/`, or point `--from` at it.
4. **Restore the settings** (`.env`, server registry, image pins):

   ```bash
   ./scripts/restore.sh --state --from /path/to/ai-engineering-lab/20261201-030000
   ```

   A file that differs from the one in place is kept beside it as `<file>.before-restore-<time>`.
5. **Install the stacks** (`./ai-engineering-lab.sh` → **Install all stacks for this server**). This creates empty volumes and starts them.
6. **Restore the data:**

   ```bash
   ./scripts/restore.sh --all --from /path/to/ai-engineering-lab/20261201-030000
   ```

7. **If PostgreSQL won't start from its volume,** load the SQL dump into a fresh database instead: restore the other stacks, delete the `ailab-postgres-data` volume's contents or reinstall the stack, then

   ```bash
   gunzip -c postgresql.sql.gz | docker exec -i ailab-postgres psql -U postgres
   ```

8. **Open the firewall** (**Firewall (UFW)**) and, in multi-server mode, run **Sync server list** once the other servers are reachable.

Test this once on a spare machine or VM before you need it.

## Where it is in the code

`scripts/backup.sh` (backup, `--scheduled`, `--test-remote`, `--push`), `scripts/restore.sh` (`--state`), `scripts/backup-schedule.sh` (the timer) and the `backup_*` functions in `scripts/lib-ai-engineering-lab.sh` (settings, validation, status). The menu is `backup_settings_menu` in `ai-engineering-lab.sh`.
