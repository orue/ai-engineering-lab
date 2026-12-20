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

```bash
# Total journal disk usage
journalctl --user --disk-usage

# System-wide (requires sudo)
sudo journalctl --disk-usage
```

## Cleaning Up Logs

### By size — keep only the most recent logs up to a size limit

```bash
journalctl --user --vacuum-size=500M
```

### By time — remove logs older than a duration

```bash
journalctl --user --vacuum-time=30d
```

### By number of files

```bash
journalctl --user --vacuum-files=5
```

## Limiting Log Growth

To prevent logs from growing indefinitely, configure journald limits.

### User journal limits

Create or edit `~/.config/systemd/user.conf`:

```ini
[Journal]
SystemMaxUse=500M
SystemMaxFileSize=50M
MaxRetentionSec=30d
```

Then restart the user journal:

```bash
systemctl --user restart systemd-journald
```

### System-wide limits (requires sudo)

Edit `/etc/systemd/journald.conf`:

```ini
[Journal]
SystemMaxUse=1G
SystemMaxFileSize=100M
MaxRetentionSec=90d
```

Then restart:

```bash
sudo systemctl restart systemd-journald
```

## Scheduled Cleanup

Add a cron job or systemd timer to vacuum logs regularly:

```bash
# Add to crontab (runs weekly, keeps last 500MB)
crontab -e
```

```
0 3 * * 0 journalctl --user --vacuum-size=500M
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
cd ~/.config/ai-engineering-lab/compose/garage && docker compose up -d
```
