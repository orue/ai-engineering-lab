# Log Management

Container logs are managed by journald (systemd's logging service). Over time, logs can consume significant disk space. This guide covers viewing, managing, and limiting log growth.

## Viewing Logs

The compose files send each container's output to journald (`logging: driver: journald`), and `docker logs` reads it from there:

```bash
# Follow logs in real time
docker logs -f ailab-postgres

# Last 50 lines
docker logs --tail 50 ailab-postgres

# Since a time
docker logs --since 1h ailab-postgres

# The same through journald (rootful Docker; add --user under rootless Docker)
sudo journalctl CONTAINER_NAME=ailab-postgres --no-pager -n 100 -b
```

## Checking Log Disk Usage

Rootful Docker logs to the system journal; rootless Docker logs to your user journal.

```bash
# Rootful: the system journal
sudo journalctl --disk-usage

# Rootless: your user journal
journalctl --user --disk-usage
```

## Cleaning Up Logs

Vacuuming the system journal (rootful) removes old logs of the whole system, not just the containers'.

### By size — keep only the most recent logs up to a size limit

```bash
# Rootful and rootless (the journal files are root-owned, so --user can't delete them)
sudo journalctl --vacuum-size=500M
```

### By time — remove logs older than a duration

```bash
# Rootful and rootless (the journal files are root-owned, so --user can't delete them)
sudo journalctl --vacuum-time=30d
```

### By number of files

```bash
# Rootful and rootless (the journal files are root-owned, so --user can't delete them)
sudo journalctl --vacuum-files=5
```

## Limiting Log Growth

To prevent logs from growing indefinitely, configure journald limits. This is the same for rootful and rootless Docker: journald is a system service and reads its settings from `/etc/systemd/journald.conf` and its drop-ins. The limits cover the whole system's journal, including the per-user journals, not only the containers' logs. They apply to the persistent journal (`/var/log/journal`, which Ubuntu uses by default).

Create a drop-in (requires sudo):

```bash
sudo mkdir -p /etc/systemd/journald.conf.d
sudo tee /etc/systemd/journald.conf.d/ailab.conf >/dev/null <<'EOF'
[Journal]
SystemMaxUse=1G
SystemMaxFileSize=100M
MaxRetentionSec=90d
EOF
```

Then restart journald:

```bash
sudo systemctl restart systemd-journald
```

`SystemMaxUse` is the total cap, `SystemMaxFileSize` the size of one file before it rotates (journald's default is one eighth of the cap), and `MaxRetentionSec` the age after which old entries are deleted. Whichever limit is reached first applies.

## Scheduled Cleanup

Add a cron job or systemd timer to vacuum logs regularly. Each job runs weekly and keeps the last 500MB.

Edit root's crontab, for rootful and rootless alike (`journalctl --user --vacuum-*` can't delete the root-owned journal files).

```bash
sudo crontab -e
```

```
0 3 * * 0 journalctl --vacuum-size=500M
```

## Per-Container Log Filtering

Find which container generates the most logs:

```bash
# Lines logged by each container in the last hour
for c in $(docker ps --format '{{.Names}}'); do
  echo "$c $(docker logs --since 1h "$c" 2>&1 | wc -l)"
done | sort -k2 -n -r
```

To reduce log verbosity for a noisy container, add environment variables in its service in `compose/<stack>/compose.yaml` (the deployed copy is in `~/.config/ai-engineering-lab/compose/<stack>/`). For example:

```yaml
    environment:
      RUST_LOG: warn
```

Then apply it:

```bash
cd ~/.config/ai-engineering-lab/compose/object-storage && docker compose up -d
```

This edits the deployed copy only. `./scripts/update.sh` and re-running the installer overwrite it from the repo, so repeat the edit afterwards. A plain `docker compose up -d` ignores the stack's `.compose-files` (for example the GPU override), so for a stack that uses one, re-run its installer instead.
