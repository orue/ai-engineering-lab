# TODO

Future improvements and features for the homelab infrastructure.

## Observability

- [ ] **Loki + Promtail** — Centralized log aggregation to view all container logs in Grafana
- [ ] **Alerting rules** — Prometheus alerts for disk full, container down, high CPU/memory

## Security

- [ ] **Let's Encrypt TLS** — Replace internal CA with real certificates using DNS challenge and wildcard certs (see `docs/HTTPS-SETUP.md`)

## Automation

- [ ] **Scheduled backups** — Cron job for automated backups via `backup.sh`
- [ ] **Update notifications** — Get notified when container images have newer versions available

## UX/UI

- [ ] **Catppuccin Macchiato palette** — Adopt consistent color scheme across all scripts (see `IMPLEMENTATION-PLAN.md`)
- [ ] **Shared UI helpers** — Centralize headers, menus, and formatting in `lib-homelab.sh`
- [ ] **Service URLs display** — Quick-access list of all running service endpoints
- [ ] **Service logs viewer** — View container logs from the main menu
- [ ] **Disk/resource usage** — Show storage, memory, and volume usage summary

## Code Quality

- [ ] **Deduplicate stack data** — Stack definitions duplicated across install.sh, destroy.sh, update.sh, migrate.sh, restore.sh — centralize in lib-homelab.sh
- [ ] **Source lib-homelab.sh everywhere** — `backup.sh` and `ufw-setup.sh` don't source it (no colors, no shared functions)
