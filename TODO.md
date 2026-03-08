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
