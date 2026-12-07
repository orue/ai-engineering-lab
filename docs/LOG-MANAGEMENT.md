# Log Management

Container logs are managed by journald (systemd's logging service). Over time, logs can consume significant disk space. This guide covers viewing, managing, and limiting log growth.

## Viewing Logs

```bash
# Follow logs in real time
journalctl --user -u ailab-postgres.service -f

# Last 50 lines
journalctl --user -u ailab-postgres.service --no-pager -n 50

# Logs since last boot
journalctl --user -u ailab-postgres.service -b

# Logs from a time range
journalctl --user -u ailab-postgres.service --since "2025-01-01" --until "2025-01-02"

# All container logs
journalctl --user -u 'podman-*' --no-pager -n 100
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

Find which service generates the most logs:

```bash
# List log sizes per unit
journalctl --user --output=short -u ailab-postgres.service --disk-usage
journalctl --user --output=short -u ailab-garage.service --disk-usage
journalctl --user --output=short -u ailab-litellm.service --disk-usage
```

To reduce log verbosity for a noisy container, add environment variables in the quadlet `.container` file. For example:

```ini
# Reduce a service's log verbosity
Environment=RUST_LOG=warn
```

Then reload and restart:

```bash
systemctl --user daemon-reload
systemctl --user restart ailab-garage.service
```
