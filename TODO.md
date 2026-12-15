# TODO

Future improvements and features for the AI-LAB infrastructure.

## Observability

## Dashboard

- [ ] **Terminal UI (TUI) over SSH** — A terminal version of the dashboard to reach the server over SSH: the same catalog, stack status and RAM budget as the web dashboard, with no browser or open ports needed


## Security


## Automation

- [x] **Scheduled backups** — A systemd timer runs `backup.sh` on the days and times set in the menu, with an optional off-site copy (see `docs/BACKUP.md`)
- [ ] **Update notifications** — Get notified when container images have newer versions available
