# CLAUDE.md

Guidance for Claude Code (claude.ai/code) in this repository. Rules live here; internals are in [docs/DEVELOPER-REFERENCE.md](docs/DEVELOPER-REFERENCE.md).

## Project Overview

Container infrastructure for a home server on Ubuntu 24.04 LTS or newer. Every stack is a Docker Compose project in `compose/<stack>/`, run rootful or rootless. Docker is the only runtime, recorded as `RUNTIME=docker` (with `DOCKER_MODE=rootful|rootless`) in `.ai-engineering-lab.conf`; setup writes it and `uninstall-runtime.sh` clears it. **Podman was removed**: a conf that says `RUNTIME=podman` is refused, and the fix is in docs/CONTAINER-RUNTIME.md "Servers that ran Podman" (old scripts at commit `eb1a132`). Never add code that guesses the runtime from what's installed, and never reintroduce Podman-specific code, quadlets or a second runtime. The project is bash scripts plus YAML, with no compiled code and no package manager for the scripts (the dashboard uses npm). Unit tests (bats) are in `tests/`.

## Development vs. Deployment

This repo is edited here but **runs on a separate remote Ubuntu server**; Claude Code has no SSH access to it. Nothing changes there until:

1. Commit and push from here.
2. `git pull` on the server.
3. Re-run the relevant script there (`./scripts/install-<stack>.sh`, `./scripts/update.sh`, ...); pulling alone doesn't reload running containers.

To diagnose a production issue, ask the user to run and paste back `./scripts/health.sh`, `docker ps -a` and `docker logs <container>` (`journalctl --user -xeu` for the backup and status timers). Don't assume you can execute or verify anything on the server.

## Common Commands

```bash
./ai-engineering-lab.sh                      # main entry point: interactive menu
./scripts/setup-docker.sh [--mode rootful|rootless]   # Docker setup; records RUNTIME and DOCKER_MODE
./scripts/update-runtime.sh [--update] [--yes]        # update Docker packages / pin a Docker version
./scripts/uninstall-runtime.sh [--dry-run|--verify]   # remove Docker; blocked while stacks are installed; keeps .env/conf
./scripts/upgrade-os.sh [--lts|--latest]     # Ubuntu release upgrade; re-run after the reboot
./scripts/install-<stack>.sh                 # install one stack, e.g. install-postgres.sh
./scripts/health.sh                          # service health
./scripts/update.sh                          # re-pull pinned image versions
./scripts/upgrade.sh                         # bump pinned versions to latest
./scripts/backup.sh                          # also takes --scheduled, --test-remote, --push
./scripts/restore.sh                         # --state restores only .env, the server list and image pins
./scripts/backup-schedule.sh [status|enable|disable|apply]   # scheduled backup (systemd user timer)
./scripts/destroy.sh                         # destroy one or all installed stacks with volumes and images
./scripts/reset.sh [--dry-run]               # remove everything the lab created; --full also wipes Docker's data
./scripts/reset.sh --leftovers               # remove only what's left of stacks the project no longer has
./scripts/migrate.sh                         # move a stack to another server (multi-server)
./scripts/sync-servers.sh [--check|--force]  # copy, compare or force the server registry (multi-server)
./scripts/servers.sh [list|status|fix|add <name> <address>|remove <name> [--unplace]]   # manage servers; fix [--yes]
(cd compose/<stack> && docker compose config -q)   # validate a compose file; no daemon needed
./tests/run.sh                               # unit tests (needs Docker, except on Linux with bats installed)
cspell --config cspell.json .                # spell check
(cd dashboard && npm ci --ignore-scripts && npm run build)   # dashboard build check
```

The scripts have no build step. The unit tests use no real runtime, so they can't show that a stack starts or a restore works; that needs the server. `tests/TEST-PLAN.md` says what they cover and how to write them. CI (`.github/workflows/lint.yml`) runs `Lint` (ShellCheck pinned to v0.12.0, cspell, compose config, the example tests, the dashboard build) and `Unit tests` (`./tests/run.sh --docker`); details in CONTRIBUTING.md "Checks before you push". Before pushing run `shellcheck ai-engineering-lab.sh scripts/*.sh scripts/stacks/*.sh tests/*.sh tests/helpers.bash tests/unit/*.bats`, `cspell` and `./tests/run.sh`. New words go in `cspell.json`.

## Where things live

Look here before grepping; each section of docs/DEVELOPER-REFERENCE.md covers one area.

- Menu, pinned header, `run_step`: `ai-engineering-lab.sh` ([Entry Point](docs/DEVELOPER-REFERENCE.md#entry-point-ai-engineering-labsh))
- Stack metadata, runtime abstraction, lifecycle helpers, backups: `scripts/lib-ai-engineering-lab.sh` ([Central Library](docs/DEVELOPER-REFERENCE.md#central-library-scriptslib-ai-engineering-labsh))
- Server scan and saved profiles: `scripts/lib-server-profile.sh` ([Server scan](docs/DEVELOPER-REFERENCE.md#server-scan))
- Requirements and fit verdicts per stack: `scripts/lib-recommend.sh` ([Recommendations](docs/DEVELOPER-REFERENCE.md#recommendations))
- Multi-server placement proposals and the ports needed between servers: `scripts/lib-placement.sh` ([Placement](docs/DEVELOPER-REFERENCE.md#placement))
- Publish address and first-install passwords: `scripts/lib-access.sh` ([Publish address and passwords](docs/DEVELOPER-REFERENCE.md#publish-address-and-passwords))
- Dashboard: `dashboard/` ([Dashboard](docs/DEVELOPER-REFERENCE.md#dashboard-dashboard))
- Stack definitions: `compose/<stack>/` ([Compose Files](docs/DEVELOPER-REFERENCE.md#compose-files-composestack))
- Installers: `scripts/install-<stack>.sh` ([Install Scripts](docs/DEVELOPER-REFERENCE.md#install-scripts-scriptsinstall-stacksh))
- Static config templates: `configs/<stack>/` ([Config Files](docs/DEVELOPER-REFERENCE.md#config-files-configsstack))
- `.env`, `.ai-engineering-lab.conf`, both under `~/.config/containers/systemd/` ([Environment Variables](docs/DEVELOPER-REFERENCE.md#environment-variables))
- Server registry, placement, SSH ([Multi-Server Support](docs/DEVELOPER-REFERENCE.md#multi-server-support))
- Adding a stack: CONTRIBUTING.md "Adding a stack"; a stack PR edits only files with its name in the path (spelling in a `cspell:words` comment, changelog in `changelog.d/<stack>.md`).

## Rules

**Runtime.** `AI_ENGINEERING_LAB_RUNTIME` comes only from `RUNTIME=` in the conf, never autodetected. Every script goes through the library's runtime helpers (`engine`, `service_ctl`, `compose_cmd`, ...) instead of calling `docker` or `systemctl` directly. Scripts that delete or overwrite (`reset.sh`, `uninstall-runtime.sh`, `destroy.sh`, `start-fresh.sh`, `restore.sh`, `backup.sh`, `migrate.sh`) call `use_lab_docker_endpoint` first; the menu runs its deletions through `on_lab_docker`. `destroy.sh` and `reset.sh` (except `--dry-run`) check `runtime_query_problem`/`require_reachable_runtime` first, so an unanswered query is never read as "nothing there". `reset.sh` never prunes except with `--full`; otherwise it removes only what the stack definitions name. `uninstall-runtime.sh` keeps `.env` and the conf. `destroy_stack` returns 2 when something is left; callers looping over stacks must handle it.

**Menu and UI.** The menu opens straight in with no blocking checks (the one exception is the gum auto-install); problems show up as header hints. Service states come from one batched live query per screen (`refresh_states`), never per-service calls or stored config, so startup stays fast; when the query can't run, states are *unknown* with a reason, not "nothing installed" (listing screens guard with `states_or_explain`). Prompts wait with `read -t 1` in a loop so the resize trap can run. Pass `--height` from `ui_max_height` to every `gum choose`/`gum filter`; a taller list garbles the pinned header. Use `apt-get`, not `apt` (its progress bar resets the scroll region). Steps that trap INT call `default_int_trap` afterwards, not `trap - INT`. Use the `ui_*` wrappers so plain mode works. Keep picker labels short so they never wrap. Update the table in docs/MENU.md when you add, rename or remove a menu option.

**Library and stacks.** Stack metadata lives only in `scripts/lib-ai-engineering-lab.sh` (the nine built-in stacks), `scripts/stacks/<stack>.sh` (the rest) and `scripts/lib-recommend.sh`; read it from there, never copy it into a script. Every catalog stack needs the required arrays (a test checks). Never add a hardware threshold outside `lib-recommend.sh`. Every stack needs `docs/stacks/<stack>.md` and `docs/access/<stack>.md`. `scan_server` is read-only (no root, no network calls) and the menu never scans on its own. Server-profile files are parsed, never sourced; bump `SERVER_PROFILE_FORMAT` when a key's meaning changes.

**Data safety.** Never read or write a volume's `Mountpoint` directly (not accessible under rootful Docker); seed and copy volumes through a helper container (`volume_write_file`, as `backup.sh`/`restore.sh`/`migrate.sh` do). Leftover cleanup (`reset.sh --leftovers`) removes only what retired stacks created, never what a current stack uses; leftover volumes are deleted one by one, only after asking. Scripts read single `.env` keys with `get_env_value`; never `source` it.

**Image pins.** `upgrade.sh` never edits tracked files (that made `git pull` on the server conflict). It records each chosen version in `~/.config/ai-engineering-lab/image-pins` and rewrites only the lab's deployed definitions; `stage_stack` applies the pins and `update.sh` pulls the deployed files. Bumping a default tag is a normal repo change (commit it in the compose file and `STACK_IMAGES`); a server's older pin then matches no default and is ignored. **PostgreSQL and MongoDB are held:** `upgrade.sh` never changes their version (`image_held`), because a new major can't start on the data volume (MongoDB moves one major at a time, by hand). Held images: `pgvector/pgvector` (and the old `library/postgres`) and `library/mongo`.

**Backups.** Settings live in `.env` (`BACKUP_DEST`, `MAX_BACKUPS`, `BACKUP_STACKS`, `BACKUP_STATE`, `BACKUP_PG_DUMP`, `BACKUP_DAYS`, `BACKUP_TIMES`, `BACKUP_REMOTE`). Read with `backup_setting`; change with `backup_set`/`backup_unset` (`backup_set` validates); validate any value with `backup_validate` before it reaches `rsync`/`ssh` or a systemd unit. A failed off-site copy never removes the local backup. See docs/BACKUP.md.

**Dashboard.** No backend, no login, no CDN, no CORS header; it reads only the JSON files and the `docs/` copy in its volume. Raise `DASHBOARD_SCHEMA` (and `SCHEMA` in `dashboard/src/types.ts`) when a field is removed, renamed or changes meaning; the contract is in docs/stacks/dashboard.md. Other servers push a line-based `_status_report`; `dashboard_status_json` validates every line, so never pass a sender's text through. `servers.json` is public to the LAN: keep it to the allowlisted scan fields.

**Compose and network.** Container, volume (`name:`) and network names are prefixed `ailab-` and must match `STACK_SERVICES`, `STACK_VOLUMES` and `STACK_NETWORKS`, so backups, `migrate.sh`, destroy and reset find them (stack keys have no prefix). The shared `ailab-net` belongs to no stack: never add it to `STACK_NETWORKS`. Installers get another service's address from `lab_endpoint <stack> <container> <container port> <published port>`; never hard-code `host.containers.internal` as another service's address. Repo compose files keep the plain `"<host>:<container>"` port form that `apply_publish_address` rewrites. Host-side checks use `probe_host`, not `localhost`. Passwords a service stores on first start go through `ensure_real_secret`.

**Multi-server.** `parse_registry` is strict and loads nothing on any bad line. Registry fields (names, addresses, users, paths) go into SSH commands unquoted, so every one must match its `_REG_*` pattern (`registry_field_ok`); never loosen those patterns. Change the registry only through `registry_set_server`/`registry_place_stack` then `write_registry`; never edit `SERVER_*` or write the file directly. There is no primary server: anything that changes the registry first calls `check_registry_current`. Installers, `destroy_stack`, `start-fresh.sh` and `reset.sh` don't change placements. Add a `CROSS_CALLS` line when a stack starts calling another.

## Bash Conventions

- Executable scripts use `set -euo pipefail`; `lib-ai-engineering-lab.sh` is sourced, so it deliberately omits it to avoid killing the parent shell.
- Parse CSV values with `IFS=',' read -ra arr <<< "$var"`; Bash 4+ associative arrays are used throughout.
- Scripts target Ubuntu 24.04 / bash 5; macOS bash 3.x is not supported.
- Style rules (indent, tests, quoting, stderr, the `grep -q` pipeline rule, file comments) are in CONTRIBUTING.md "Shell style".

## Merging pull requests

When the repository owner asks to merge one of their own pull requests, merge it even if branch protection blocks it (a required review or another rule): `gh pr merge <number> --squash --admin`. Squash, like the earlier PRs. Don't wait for a review or ask them to change the protection. This applies only when they ask: never merge, push or bypass protection on your own.
