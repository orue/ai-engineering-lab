# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Container infrastructure for a home server using **Podman Quadlets** on Ubuntu 24.04 LTS. All services run rootless under systemd. The project is entirely **bash scripts** — no compiled code, no package manager, no test runner.

## Development vs. Deployment

This repo is edited here (locally/in this environment) but **runs on a separate remote Ubuntu server** — Claude Code has no SSH access to it. Nothing you change here takes effect until it's deployed:

1. Commit and push changes from here.
2. `git pull` on the remote server (in the repo clone there).
3. Re-run the relevant script on the remote server (`./scripts/install-<stack>.sh`, `./scripts/update.sh`, etc.) — pulling alone doesn't reload running quadlets/services.

When diagnosing a production issue (failed service, bad config, etc.), ask the user to run and paste back `systemctl --user status`/`journalctl --user -xeu` output — don't assume you can execute or verify anything on the server directly.

## Common Commands

```bash
# Main entry point — interactive menu for all operations
./scripts/install.sh

# Initial Podman setup (run once on a new server)
./scripts/setup-podman.sh

# Install a specific stack
./scripts/install-<stack>.sh     # e.g., install-postgresql.sh

# Check service health
./scripts/health.sh

# Re-pull pinned image versions / bump pinned versions to latest
./scripts/update.sh
./scripts/upgrade.sh

# Backup / restore Podman volumes
./scripts/backup.sh
./scripts/restore.sh

# Remove a stack (containers, optionally volumes/images)
./scripts/destroy.sh

# Migrate a stack from one server to another (multi-server setups)
./scripts/migrate.sh

# Validate quadlet file syntax (on target Ubuntu server)
/usr/libexec/podman/quadlet --dryrun --user

# Spell check
cspell --config cspell.json .
```

There is no build step, no linting beyond `cspell`, and no automated tests.

## Architecture

### Central Library: `scripts/lib-homelab.sh`

Single source of truth for all stack metadata. **Adding or changing a stack requires editing this file.** It defines associative arrays:

- `STACK_ORDER` — display order in menus
- `STACK_NAMES`, `STACK_DESCRIPTIONS` — UI text
- `STACK_SERVICES` — CSV of systemd service unit names
- `STACK_QUADLETS` — CSV of quadlet filenames to copy
- `STACK_VOLUMES` — CSV of Podman volume names
- `STACK_IMAGES` — CSV of container images
- `STACK_SCRIPTS` — path to the installer script
- `SERVICE_INFO`, `SERVICE_UFW_PORTS` — ports and firewall rules

It also defines the UI wrapper functions (`ui_choose`, `ui_confirm`, `ui_spin`, `ui_input`, `ui_header`, `ui_success/warning/error`) that use `gum` when available and fall back to plain bash otherwise.

### Quadlet Files: `quadlets/<stack>/`

Declarative systemd unit definitions (`*.container`, `*.volume`, `*.network`). Install scripts copy these to `~/.config/containers/systemd/` on the target server, then run `systemctl --user daemon-reload`. Quadlets are processed by the podman quadlet generator into systemd service units automatically.

### Install Scripts: `scripts/install-<stack>.sh`

All follow the same pattern (heavily duplicated boilerplate — see Known Issues below):
1. Check prerequisites (podman, lingering, quadlet dir, `.env` file)
2. Copy quadlet files from repo → `~/.config/containers/systemd/`
3. Copy/generate config files (see below — destination varies by stack)
4. `systemctl --user daemon-reload && systemctl --user start <services>`
5. Print access URLs and next steps

### Config Files: `configs/<stack>/`

Static configuration templates for services that need config beyond env vars (Caddyfiles, `prometheus.yml`, `mongod.conf`, `jupyterhub_config.py`, Grafana provisioning YAML, etc.). Destination depends on the stack, **not** a uniform `$HOME/containers/<stack>/` path:
- Most (`mongodb`, `monitoring`, `jupyterhub`) copy the file straight into `~/.config/containers/systemd/` alongside the quadlets.
- `dashboard` and `caddy-proxy` `sed`-template placeholders (e.g. `__OLLAMA_HOST__`) into a tempfile with resolved multi-server hostnames, then seed it into the stack's named Podman volume via a one-shot `podman run ... cp` (not written to the host filesystem at all).

### Environment Variables

Template at `.env.example`. Must be copied to `~/.config/containers/systemd/.env` on the server. All quadlets reference it via `EnvironmentFile=%h/.config/containers/systemd/.env`. Contains credentials and cross-server host variables (set automatically by `setup-servers.sh` in multi-server mode).

### Multi-Server Support

`setup-servers.sh` writes server assignments to `~/.config/containers/systemd/.homelab.conf`. Helpers in `lib-homelab.sh` (`is_local_stack`, `get_stack_host`, `update_env_hosts`) use this file to decide which stacks run on the current machine.

## Bash Conventions

- All executable scripts use `set -euo pipefail` (strict mode) — except `lib-homelab.sh`, which is sourced rather than run, so it deliberately omits it to avoid killing the parent shell on an unrelated error.
- CSV values are parsed with `IFS=',' read -ra arr <<< "$var"`
- Bash 4+ associative arrays are used throughout
- Theme: Catppuccin Macchiato palette via ANSI 256-color codes and gum env vars (e.g., `GUM_CHOOSE_SELECTED_FOREGROUND`)
- Scripts are written for Ubuntu 24.04 / bash 5 — macOS bash (3.x) is not supported

## Known Issues / Improvement Opportunities

- **`install-<stack>.sh` scripts are heavily duplicated.** Each one repeats the same prerequisite checks (podman present, lingering enabled, `.env` exists), `mkdir`/`cp`/`daemon-reload`/`start` sequence, differing only in which files get copied and what text gets printed. A generic `install-stack.sh <stack>` driven by `STACK_QUADLETS`/`STACK_SERVICES` in `lib-homelab.sh`, with per-stack scripts reduced to the genuinely custom parts (env var requirements, Caddyfile templating, post-install messages), would cut this down significantly and remove a recurring source of drift between scripts.
- **`quadlets/n8n/` and `quadlets/open-webui/` are empty directories** not referenced anywhere in `lib-homelab.sh`, `configs/`, `docs/`, or `README.md`. Dead scaffolding — either build them out or remove them.
- **`ollama.container` / `ollama-gpu.container` share `ContainerName=ollama`, and `install-ollama.sh` doesn't clean up the variant it isn't installing.** If a server ever accumulates both quadlet files in `~/.config/containers/systemd/` (e.g. from switching CPU↔GPU by hand, or a stale file from an old install), the second unit to start fails because the container name is taken. `install-ollama.sh` should `rm -f` the other variant's quadlet file before copying the selected one.
- **Health checks are inconsistent**: `pgadmin.container` and `monitoring/node-exporter.container` have no `HealthCmd`, while every other `*.container` in the repo does. Worth adding for parity (pgAdmin has a `/misc/ping` endpoint; node-exporter has `/metrics`) or documenting why they're intentionally skipped.
- **`validate_env`'s `required_vars` list doesn't cover every stack** — e.g. no check for `GF_SECURITY_ADMIN_PASSWORD` (Grafana) being unset, even though it *is* checked against the `changeme_` default in `password_vars`. Minor, but means a missing Grafana password won't be flagged the way a missing Postgres password is.
