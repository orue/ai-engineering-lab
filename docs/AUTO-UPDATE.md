# Auto-Update

Podman can automatically pull newer container images and restart services using `podman auto-update` and a systemd timer.

## How It Works

Each quadlet `.container` file includes an `AutoUpdate` directive:

- **`AutoUpdate=registry`** — Podman checks the remote registry for a newer image digest. If one exists, it pulls the new image and restarts the container. Used by every stack.
- **`AutoUpdate=local`** — Podman checks if the local image has been rebuilt (e.g., `podman build`). Only useful for images you build yourself; no stack in this project uses it.

## Enable Auto-Update

The systemd timer runs `podman auto-update` on a schedule:

```bash
systemctl --user enable --now podman-auto-update.timer
```

Verify the timer is active:

```bash
systemctl --user status podman-auto-update.timer
systemctl --user list-timers podman-auto-update
```

By default, the timer runs daily. To customize the schedule, override the timer:

```bash
systemctl --user edit podman-auto-update.timer
```

Add a custom schedule (e.g., every 6 hours):

```ini
[Timer]
OnCalendar=
OnCalendar=*-*-* 00/6:00:00
```

## Manual Update

Run a one-off update check without waiting for the timer:

```bash
podman auto-update
```

To see what would be updated without actually doing it:

```bash
podman auto-update --dry-run
```

## Check Update Policy Per Container

View the auto-update policy for all running containers:

```bash
podman auto-update --dry-run --format "{{.Unit}} {{.Image}} {{.Policy}} {{.Updated}}"
```

## Pinned Versions

This project pins images to specific versions (e.g., `pgvector/pgvector:0.8.7-pg17-trixie`, `caddy:2.11.2-alpine`). Auto-update will only pull a new image if the same tag points to a newer digest — it won't jump to a new major version.

To upgrade to a new version, update the image tag in the quadlet file and run:

```bash
./scripts/update.sh
# Pick 1) Update All — syncs quadlets, pulls images, restarts
```

## Disabling Auto-Update

To disable the timer:

```bash
systemctl --user disable --now podman-auto-update.timer
```

To disable auto-update for a specific container, remove the `AutoUpdate=` line from its `.container` quadlet file and reload:

```bash
systemctl --user daemon-reload
```
