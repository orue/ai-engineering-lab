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

# Lab reset — remove ALL stacks on this server to start from scratch
# (--full also runs `podman system reset`; asks whether to wipe .env/.homelab.conf)
./scripts/reset.sh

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
- `STACK_CONFIG_FILES` — CSV of config files copied into the quadlet dir (removed on destroy)
- `SERVICE_INFO`, `SERVICE_UFW_PORTS` — ports and firewall rules

It also defines the UI wrapper functions (`ui_choose`, `ui_confirm`, `ui_spin`, `ui_input`, `ui_header`, `ui_success/warning/error`) that use `gum` when available and fall back to plain bash otherwise, plus two install-script helpers: `check_install_prereqs` (podman + lingering checks) and `copy_stack_quadlets <stack>` (copies every file listed for that stack in `STACK_QUADLETS`). Every `install-<stack>.sh` calls both instead of re-implementing them. It also holds `destroy_stack <stack>` (idempotent teardown: services, containers, quadlets, copied config files, networks, volumes, images), shared by `destroy.sh` and `reset.sh`.

### Quadlet Files: `quadlets/<stack>/`

Declarative systemd unit definitions (`*.container`, `*.volume`, `*.network`). Install scripts copy these to `~/.config/containers/systemd/` on the target server, then run `systemctl --user daemon-reload`. Quadlets are processed by the podman quadlet generator into systemd service units automatically.

### Install Scripts: `scripts/install-<stack>.sh`

All follow the same pattern, sharing the prereq/copy boilerplate via `lib-homelab.sh` (see above):
1. `check_install_prereqs` (podman, lingering) + a stack-specific `.env` check where needed
2. `copy_stack_quadlets "<stack>"` → `~/.config/containers/systemd/`
3. Copy/generate config files (see below — destination varies by stack)
4. `systemctl --user daemon-reload && systemctl --user start <services>`
5. Print access URLs and next steps

Beyond that shared skeleton, each script still has real per-stack logic that's deliberately *not* factored out: `install-ollama.sh` does GPU/CDI detection, `install-dashboard.sh`/`install-caddy-proxy.sh` template Caddyfiles and seed volumes, `install-monitoring.sh` downloads Grafana dashboards, `install-jupyterhub.sh` builds a custom image.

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
