# TODO

Future improvements and features for the AI-LAB infrastructure.

## Observability

- [ ] **Loki + Promtail** — Centralized log aggregation to view all container logs in Grafana
- [ ] **Alerting rules** — Prometheus alerts for disk full, container down, high CPU/memory

## Security

- [ ] **Let's Encrypt TLS** — Replace internal CA with real certificates using DNS challenge and wildcard certs (see `docs/HTTPS-SETUP.md`)

## Automation

- [x] **Scheduled backups** — A systemd timer runs `backup.sh` on the days and times set in the menu, with an optional off-site copy (see `docs/BACKUP.md`)
- [ ] **Update notifications** — Get notified when container images have newer versions available
