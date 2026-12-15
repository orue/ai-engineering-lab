# TODO

Future improvements and features for the AI-LAB infrastructure.

## Observability

## Dashboard

- [ ] **Terminal UI (TUI) over SSH** — A terminal version of the dashboard to reach the server over SSH: the same catalog, stack status and RAM budget as the web dashboard, with no browser or open ports needed


## Stacks

- [ ] **Kubernetes (k3s) to learn on** — A lightweight Kubernetes cluster as an optional stack, for practising deployments, services and ingress on the lab, and for running workloads from the other stacks (a model server, a pipeline job). It is something to learn and run workloads on, not how the lab places its own stacks: multi-server mode stays a static placement map. Needs: a catalog entry (a later phase, next to MLOps), a quadlet and a compose definition kept in sync, its own `ailab-` names and volumes, and a RAM and ports budget in the recommendations. Open question: how its storage fits the backup and migrate scripts

## Security


## Automation

- [x] **Scheduled backups** — A systemd timer runs `backup.sh` on the days and times set in the menu, with an optional off-site copy (see `docs/BACKUP.md`)
- [ ] **Update notifications** — Get notified when container images have newer versions available
