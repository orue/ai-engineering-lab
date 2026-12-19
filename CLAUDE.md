# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Container infrastructure for a home server on Ubuntu 24.04 LTS or newer. Stacks run on **Podman Quadlets** (default, rootless under systemd) or **Docker Compose** (rootful or rootless); every stack is defined for both. Both runtimes can be installed at once, but exactly one is the **active runtime**, recorded as `RUNTIME=` in `.ai-engineering-lab.conf`. Setup picks the starting one; `switch-runtime.sh` is the only thing that changes it afterwards (moving the installed stacks and their data, with rollback). Only the active runtime may *run*: the other is kept stopped and disabled at boot (`sleep_runtime`), see docs/CONTAINER-RUNTIME.md. Never add code that guesses the runtime from what's installed, or that acts on the inactive runtime outside `switch-runtime.sh`, `uninstall-runtime.sh`, `reset.sh` and `update-runtime.sh --runtime`. The project is entirely **bash scripts** plus YAML/quadlet definitions — no compiled code, no package manager. Unit tests (bats) are in `tests/`.

## Development vs. Deployment

This repo is edited here (locally/in this environment) but **runs on a separate remote Ubuntu server** — Claude Code has no SSH access to it. Nothing you change here takes effect until it's deployed:

1. Commit and push changes from here.
2. `git pull` on the remote server (in the repo clone there).
3. Re-run the relevant script on the remote server (`./scripts/install-<stack>.sh`, `./scripts/update.sh`, etc.) — pulling alone doesn't reload running quadlets/services.

When diagnosing a production issue (failed service, bad config, etc.), ask the user to run and paste back `systemctl --user status`/`journalctl --user -xeu` output — don't assume you can execute or verify anything on the server directly.

## Common Commands

```bash
# Main entry point — interactive menu for all operations
./ai-engineering-lab.sh

# Runtime setup — the first one becomes the active runtime (RUNTIME= in .ai-engineering-lab.conf);
# a second one is installed alongside without changing it
./scripts/setup-podman.sh
./scripts/setup-docker.sh [--mode rootful|rootless]

# Switch the active runtime: stop stacks on the old one (kept), install them on the new one,
# copy volume data (or --fresh), health-check; rolls back on failure/Ctrl+C. Logs to
# ~/.local/state/ai-engineering-lab/logs/. --rollback finishes an interrupted switch; --activate <rt>
# records the other runtime when the active one is gone (nothing to move)
./scripts/switch-runtime.sh [--dry-run|--fresh|--rollback|--activate <rt>]

# Both runtimes side by side + one-active-runtime conflicts (read-only; exit 1 = both run containers)
./scripts/runtime-status.sh

# Update a runtime's own packages (active by default) / pin a Docker version
./scripts/update-runtime.sh [--runtime podman|docker]

# Completely remove a runtime ("Remove runtime" in the menu). Active runtime: blocked while
# stacks use it, clears RUNTIME= only after verification passes. Inactive runtime: also deletes
# stacks a switch left stopped there. Keeps .env/.ai-engineering-lab.conf; logs to ~/.local/state/ai-engineering-lab/logs/
./scripts/uninstall-runtime.sh [--runtime <rt>] [--dry-run|--verify]

# Ubuntu release upgrade (latest LTS or latest); re-run after the reboot to finish
./scripts/upgrade-os.sh [--lts|--latest]

# Install a specific stack
./scripts/install-<stack>.sh     # e.g., install-postgres.sh

# Check service health
./scripts/health.sh

# Re-pull pinned image versions / bump pinned versions to latest
./scripts/update.sh
./scripts/upgrade.sh

# Backup / restore Podman volumes (backup.sh also takes --scheduled, --test-remote, --push;
# restore.sh --state restores only .env, the server list and image pins)
./scripts/backup.sh
./scripts/restore.sh

# Turn the scheduled backup (a systemd user timer; days/times are settings) on or off
./scripts/backup-schedule.sh [status|enable|disable|apply]

# Destroy one installed stack, or all installed ones, with their volumes and images
# (data kept by the menu's "Remove a stack" → Keep data isn't touched by "all")
./scripts/destroy.sh

# Uninstall / reset — remove everything the lab created on this server, including stacks a
# switch left stopped on the inactive runtime
# (--dry-run lists it live and changes nothing; --full also runs `podman system reset`;
# asks before deleting ai-engineering-lab: UFW rules and .env/.ai-engineering-lab.conf)
./scripts/reset.sh [--dry-run]

# Remove only what's left of stacks the project no longer has (asks per volume)
./scripts/reset.sh --leftovers

# Migrate a stack from one server to another (multi-server setups)
./scripts/migrate.sh

# Copy the server registry to every other server / compare their copies / make this
# server's copy the one everywhere after a conflict (multi-server)
./scripts/sync-servers.sh [--check|--force]

# List, check (runtime, stacks, registry serial per server), add or remove servers, or
# correct the list to what the servers run (fix [--yes])
./scripts/servers.sh [list|status|fix|add <name> <address>|remove <name> [--unplace]]

# Validate quadlet file syntax: the deployed files (on target Ubuntu server), or
# the repo's (Linux with Podman; CI runs this)
/usr/libexec/podman/quadlet --dryrun --user
./tests/check-quadlets.sh

# Validate a compose file (works locally; no daemon needed)
(cd compose/<stack> && docker compose config -q)

# Unit tests (needs Docker, except on Linux with bats installed)
./tests/run.sh

# Spell check
cspell --config cspell.json .
```

There is no build step. The unit tests use no real runtime, so they can't show that a stack starts, a quadlet is valid or a restore works; that still needs the server, apart from quadlet syntax, which CI checks with Podman's generator (`tests/check-quadlets.sh`). `tests/TEST-PLAN.md` says what they're meant to cover and how to write them. CI (`.github/workflows/lint.yml`, on pushes to main and PRs) runs two jobs, `Lint` and `Unit tests` (draft PRs skipped, a newer push cancels the PR's older run). `Lint` runs ShellCheck (pinned to v0.12.0), `cspell`, `docker compose config -q` for each stack, the example tests, the dashboard build and `./tests/check-quadlets.sh`; `Unit tests` runs `./tests/run.sh --docker`; run `shellcheck ai-engineering-lab.sh scripts/*.sh scripts/stacks/*.sh tests/*.sh tests/helpers.bash tests/unit/*.bats`, `cspell` and `./tests/run.sh` before pushing. New words go in `cspell.json`.

## Architecture

### Entry Point: `ai-engineering-lab.sh`

The interactive menu lives in `ai-engineering-lab.sh` at the project root (it resolves its own path with `readlink -f`, so it runs from any directory or through a symlink). `scripts/install.sh` is a deprecated shim that `exec`s it. The menu's entries, help text and destructive markers are all in its `MENU` array (`key|label|help`); `handle_action` maps keys to actions. It opens straight into the menu with no blocking checks — keep it that way; problems show up as header hints. The one exception is gum: when it's missing (and output is a terminal, `AI_ENGINEERING_LAB_NO_GUM` is unset and apt is available), `auto_install_gum` runs `install-gum.sh --yes` once and `exec`s the menu again with `AI_ENGINEERING_LAB_GUM_RESTARTED=1`; if that fails or is cancelled it leaves `~/.config/ai-engineering-lab/gum-auto-install-failed` and never retries on its own. `install-gum.sh` is all or nothing: it removes the apt source and key it added if the install fails or is interrupted. The screen has four labeled sections — Host, Runtime, Checks, Services — and an empty section keeps its label. Host and Runtime are part of the **pinned header**: `render_header` builds 6 lines (the AI-LAB banner in a rounded 80-column frame, or a compact one-line label under 80 columns or without UTF-8) from the `HI_*` values, which `collect_header_info` queries live each time the main menu is shown and keeps for redraws in between. `draw_header` starts each screen: it clears, draws the header and sets a terminal scroll region (`tput csr`) under it so everything else scrolls below; `repaint_header` redraws it in place after a resize (`WINCH` trap) or a step that may have reset the region. An `EXIT` trap (`restore_terminal`) always resets the region; steps that trap INT must call `default_int_trap` afterwards, not `trap - INT`. Prompts wait with `read -t 1` in a loop so the resize trap can run. It isn't pinned (`STICKY=false`) when output isn't a terminal, `tput csr` is unsupported, the terminal is under 20 rows, or `AI_ENGINEERING_LAB_NO_STICKY` is set. While pinned, `AI_ENGINEERING_LAB_ROWS` (exported) is the height below the header; `ui_max_height` caps every gum list to it, because a list taller than the region garbles gum's redraw — pass `--height` from it to any new `gum choose`/`gum filter`. Use `apt-get`, not `apt` (its progress bar resets the scroll region). Checks and Services print below the header via `hdr_line`/`hdr_more` so the label column and alignment never change. Service states for the header and submenus come from one batched live query per screen (`refresh_states`: `systemctl --user show` or `docker ps`), not per-service calls and never from stored config — keep startup fast. When the query can't run (`runtime_status` isn't `ok`), states are *unknown* with a reason (`STATES_KNOWN`/`STATES_REASON`), not "nothing installed"; listing screens guard with `states_or_explain`. "Install a stack"/"Install all" start with `prepare_install_runtime`: before setup it runs `choose_project_runtime` (the same picker as Container runtime → "Set up runtime": an installed runtime is the default, both installed → pick one, then `run_runtime_setup` runs `setup-<runtime>.sh` and `reload_runtime_config` re-reads the record); afterwards it only checks the recorded runtime. `menu_entry_shown` decides the Container runtime entries: "Set up runtime" only before a runtime is recorded; afterwards "Install Podman/Docker" (`rt_install_menu`, the one not installed — installs alongside, the active one stays), "Switch active runtime" (`rt_switch_menu` → `switch-runtime.sh`, both installed), "Roll back unfinished switch" (only while `switch_pending`), "Make the other runtime active" (active runtime not installed, other one is → `switch-runtime.sh --activate`), check/update (update asks which runtime when both are installed) and "Remove runtime" (`rt_remove_menu`, also in the Uninstall / Reset submenu; shown while `runtime_removable`). Remove asks which runtime when both are installed; the active one is refused while stacks are installed on it. When the active one's record is cleared it offers to make the other installed runtime active, then `exec`s the menu again. The Runtime header (`hv_runtime`) shows both runtimes — the active one first with its status dot and `(in use)`, the other dimmed with its version or `not installed` — dropping Docker modes and the other's version to fit; empty before setup. Checks and Services describe the active runtime only. Sub-scripts run through `run_step`, so a failure or Ctrl+C returns to the menu. The version is in `VERSION`. When you add, rename or remove a menu option, update the table in docs/MENU.md too.

### Central Library: `scripts/lib-ai-engineering-lab.sh`

Single source of truth for all stack metadata. **Adding or changing a stack requires editing this file.** It defines associative arrays:

- **Stack files:** every stack other than the nine built-in ones is `scripts/stacks/<stack>.sh`, which sets its own keys in the arrays below (and `lib-recommend.sh`'s, `CROSS_CALLS`) and may define `write_<stack>_env` and `register_<stack>_in_litellm` (adds its model to the deployed `litellm-config.yaml` whenever the llm stack's config is copied). The library sources them after every array is declared and before anything derived from `STACK_ORDER`; `STACK_STATUS` `available` adds the stack to `STACK_ORDER` before dashboard, `planned` to `PLANNED_STACKS` (both by `STACK_PHASE`, then name). `AI_ENGINEERING_LAB_STACKS_DIR` overrides the folder (tests: `no_stack_files`, or `fixture_stack_files` for the planned stacks frozen in `tests/fixtures/stacks/`). A stack PR edits only files with its name in the path (CONTRIBUTING.md "Adding a stack"); spelling goes in a `cspell:words` comment and the changelog entry in `changelog.d/<stack>.md`.
- `STACK_ORDER` — the installable stacks, in display order. `PLANNED_STACKS` (+ `PLANNED_STACK_NAMES`; every stack also has `STACK_STATUS`, `STACK_WEB_UI`, `STACK_BOOKS`, `STACK_BUILD`) are catalog-only stacks with no installer yet: catalog.sh and the dashboard list them, nothing else knows them
- Catalog arrays, required for every stack in either list (a test checks): `STACK_RAM_MB`, `STACK_PHASE` (1-database … 6-mlops, or platform), `STACK_DEPENDS`, `STACK_ROLE` (data|ai|platform), `STACK_SKILLS`, `STACK_CLOUD_EQUIV`, `STACK_DOCS_URL`, `STACK_SUMMARY`. Helpers: `catalog_stacks`, `catalog_name`, `stack_deps_resolved` (dependencies first, then `STACK_ORDER`; fails on a cycle or unknown stack), `stack_deps_missing`, `stacks_ram_total`, `host_ram_mb` (`AI_ENGINEERING_LAB_HOST_RAM_MB` overrides)
- `STACK_NAMES`, `STACK_DESCRIPTIONS` — UI text
- `STACK_SERVICES` — CSV of systemd service unit names
- `STACK_QUADLETS` — CSV of quadlet filenames to copy
- `STACK_VOLUMES` — CSV of Podman volume names
- `STACK_IMAGES` — CSV of container images
- `STACK_SCRIPTS` — path to the installer script
- `STACK_CONFIG_FILES` — CSV of config files copied from `configs/<stack>/` into `stack_config_dir` by `copy_stack_config_files` (install and `update.sh`; removed on destroy)
- `SERVICE_INFO`, `SERVICE_UFW_PORTS` — ports and firewall rules

It also holds the **runtime abstraction** — every script goes through it instead of calling `podman`/`systemctl` directly:

- `AI_ENGINEERING_LAB_RUNTIME` (`podman`|`docker`) is the **active** runtime and comes only from `RUNTIME=` in `.ai-engineering-lab.conf` — empty before setup, never autodetected. `DOCKER_MODE=` records how Docker is set up whether or not it's active (`_RECORDED_DOCKER_MODE` is the raw record; `recorded_docker_mode` falls back to `detect_docker_mode`). `runtime_chosen` tests for a record. `is_docker` tests it. `set_config_value`/`get_config_value`/`unset_config_value` edit single keys; `save_runtime_config` re-writes the runtime keys after code that regenerates the whole file (`setup-servers.sh`, `migrate.sh`); it records nothing before setup. `record_runtime_setup <rt> [mode]` is called only by the setup scripts: the first runtime becomes active, a second one only records `DOCKER_MODE`; `refuse_docker_mode_change` stops a rootful↔rootless change of an installed Docker. `set_active_runtime <rt>` writes `RUNTIME=` — only `switch-runtime.sh` calls it. `act_as_runtime <rt>` retargets every helper (`engine`, `service_state`, `stage_stack`, …) to a runtime in the current process without touching the record; `switch-runtime.sh`, `uninstall-runtime.sh`, `reset.sh` and `update-runtime.sh --runtime` use it (often in a subshell) for the inactive runtime, and `runtime_status_of <rt>` wraps it. Stacks a switch leaves on the inactive runtime are *parked*: `park_stack` (Podman: stop units, move quadlets to `AI_ENGINEERING_LAB_PARKED_DIR/podman/<stack>/`; Docker: `compose stop`), `stack_parked`, `unpark_stack`, `drop_parked_stack`. `STACK_RUNTIMES` (default both) + `stack_supports` mark single-runtime stacks, which block a switch. `switch_pending` reads the `RUNTIME_SWITCH_IN_PROGRESS="<from> <to> <stacks…>"` marker in install-state that `switch-runtime.sh` sets before changing anything and clears on success or a verified rollback. `runtime_installed`/`runtime_version <rt>` ignore Podman's `podman-docker` shim. `get_state`/`set_state`/`unset_state` edit `~/.config/ai-engineering-lab/install-state`, where the setup scripts record what they changed on the host (lingering, docker group, AppArmor profile, subuids) so `uninstall-runtime.sh` undoes only those. It lives outside `~/.config/containers` because a Podman uninstall deletes that. `uninstall-runtime.sh` sets `RUNTIME_REMOVAL_INCOMPLETE=<rt>` there before changing anything and clears it (and `RUNTIME=` when `<rt>` is the active runtime) only once verification passes (`pending_removal_runtime`, `removal_pending_for <rt>`, `runtime_removal_pending` for the active one); it keeps `.env`/`.ai-engineering-lab.conf` by copying them to `AI_ENGINEERING_LAB_SETTINGS_STASH` and back, and the library's `restore_settings_stash` puts back anything an interrupted run left there before it reads the record (a stashed file that differs from the present one moves to `AI_ENGINEERING_LAB_SETTINGS_BACKUPS`, which `report_settings_backups` names on every load). **One active runtime:** `runtime_units`/`runtime_enabled_units`/`runtime_active_units <rt>` list a runtime's systemd units (Docker's daemon/socket/containerd or rootless user unit; Podman's user socket + auto-update timer, system socket); `runtime_running`, `runtime_boot_enabled`, `runtime_query <rt> …` (queries either runtime without prompting or trusting DOCKER_HOST), `runtime_container_count`/`runtime_volume_count`, `podman_docker_shim`, `foreign_docker_host` (a DOCKER_HOST the lab didn't set, captured at load as `AI_ENGINEERING_LAB_FOREIGN_DOCKER_HOST`). `sleep_runtime <rt>` disables --now those units and records them as `RUNTIME_DISABLED_<rt>` in install-state; `wake_runtime <rt> [--enable]` starts them (temporarily, see `stop_woken_units`) or enables them and clears the record. The setup scripts sleep a second runtime right after installing it; `switch-runtime.sh` wakes the target (temporarily for its checks, then `--enable` once confirmed) and sleeps the old one after the stacks are up (rollback does the reverse); `reset.sh` wakes the inactive one only for its cleanup; `update-runtime.sh` only `try-restart`s it. `check_install_prereqs [stack]` ends with `runtime_preflight [stack]`: exit 1 when the other runtime runs containers (skipped while `AI_ENGINEERING_LAB_IN_SWITCH=1`, which `switch-runtime.sh` exports) or the stack's ports are taken (`check_stack_ports`), warnings for the other runtime running/enabled at boot and `runtime_conflict_warnings`; `ensure_runtime_running` offers to start a stopped active runtime (`AI_ENGINEERING_LAB_ASSUME_YES=1` without a tty). `runtime_status` (ok/not-chosen/missing/daemon-down/needs-sudo/no-user-systemd) is a cheap "can we query the runtime" check; `missing` means the recorded runtime isn't installed, and `runtime_problem` prints the error + fix shown in the header, Checks and scripts. `require_runtime` exits 1 on a `runtime_problem` (not-chosen/missing; `check_install_prereqs` calls it); `exit_if_no_runtime "<verb>"` lets maintenance scripts exit 0 with a note before setup and fails like `require_runtime` otherwise. `runtime_query_problem` goes further and asks the active runtime (through sudo when rootful Docker needs it), and `require_reachable_runtime` exits 1 on it. `destroy.sh` and `reset.sh` (except `--dry-run`, which warns) use these before removing anything, so an unanswered query is never read as "nothing there". For the inactive runtime, `reset.sh` starts a Docker daemon that's stopped (including one that left its socket behind); if it can't be started or queried, the reset names it and the definitions parked there, leaves them, removes the rest and exits 1 (`--dry-run` only warns). `reset.sh` never prunes: it removes only what the stack definitions name.
- `engine …` runs the active CLI (`sudo docker` for rootful Docker until the docker group applies; sets `DOCKER_HOST` for rootless).
- A *service* (e.g. `ailab-postgres.service`) is a systemd unit under Podman and the container of the same stem under Docker: `service_state` (running/stopped/not-installed), `service_ctl start|stop|restart`, `container_health`.
- Stack lifecycle: `stage_stack` (copy quadlets, or compose files + `.env` symlink), `start_stack`, `apply_stack` (pick up new definitions/images), `ensure_stack_volumes` (before seeding), `compose_cmd <stack> …`, `stack_config_dir <stack>` (where config files go), `copy_stack_config_files <stack>` (copies `STACK_CONFIG_FILES`; under Docker a `<name>.docker.<ext>` file replaces `<name>.<ext>`), `stack_image_services <stack>` (`<image> <service>` per line from the repo's `.container` files' `Image=`; `update.sh` pulls these through `pinned_image`), `seed_dashboard` (a fresh `catalog.json` into the `dashboard-app` volume; used by `install-dashboard.sh`, `update.sh` and `apply_registry_here`), `write_dashboard_status` / `refresh_dashboard_status` (`status.json` and `servers.json`, from the batched `refresh_states`, into the same volume, or this server's report over SSH to the one the dashboard is on; see Dashboard below; the menu's `handle_action`, every installer, `health.sh` and `update.sh` call the quiet one), `print_status_hint`. Installer helpers: `ensure_env_value`/`ensure_env_secret` (add a key to `.env` only when unset, so older servers pick it up), `wait_for_container`, `gpu_present`/`gpu_ready`/`gpu_apply` (Podman: CDI device added to the deployed quadlet; Docker: `compose.gpu.yaml` listed in `.compose-files`), `volume_write_file` (stdin into a volume through the helper container), `pg_exec`, `ensure_pg_database <name> <password .env key>` (role and database of that name). `refresh_states`, `all_service_units` and `remove_stack_keep_data` live here too (the menu and `start-fresh.sh` share them).
- Container, volume and network names are all prefixed `ailab-`; stack keys are not. A stack with `STACK_BUILD` has its image built on the server (`images/<stack>/`, context `STACK_BUILD_CONTEXT` when the source is elsewhere, `build_stack_image`/`ensure_stack_image`); `upgrade.sh` skips `localhost/` images.
- Host helpers for the runtime scripts: `check_supported_os`, `installed_packages`, `write_docker_apt_source`, the `*_PACKAGES` arrays.

It also defines the UI wrapper functions (`ui_choose`, `ui_confirm`, `ui_spin`, `ui_input`, `ui_header`, `ui_success/warning/error`) that use `gum` when available and fall back to plain bash otherwise (`AI_ENGINEERING_LAB_NO_GUM=1` forces plain; colors are blanked when `NO_COLOR` is set, `TERM=dumb`, or stdout is not a terminal), plus `check_install_prereqs` (runtime installed/reachable + lingering where needed) and `copy_stack_quadlets <stack>` (used by `stage_stack` under Podman). It also holds `destroy_stack <stack>` (idempotent teardown for either runtime: services/compose project, containers, quadlets or compose dir, copied config files, networks, volumes, images; it carries on past failures, names what is left and returns 2, so callers looping over stacks must handle the status), shared by `destroy.sh`, `reset.sh` and the menu's "Remove a stack". **Image pins:** `upgrade.sh` never edits tracked files (that made `git pull` on the server conflict). It records each chosen version in `~/.config/ai-engineering-lab/image-pins` (`<repo ref> <chosen ref>` per line, via `set_image_pin`) and rewrites only the lab's deployed definitions on the active runtime (`deployed_stack_files`: `STACK_QUADLETS` containers or the stacks' compose folders; never the user's own files or parked stacks). The library maps `STACK_IMAGES` through the pins when it loads (`pin_stack_images`), `stage_stack`/`copy_stack_quadlets` apply them to every file they deploy (`apply_image_pins`), and `update.sh` pulls `pinned_image <ref>`. Bumping a default tag is a normal repo change: commit the new tag in the quadlet, compose file and `STACK_IMAGES` (`update.sh` reads what to pull from the quadlets); a server's older pin then matches no default and is ignored: `pinned_image`, `pin_default_of` and `apply_image_pins` only honor pins whose default the repo still uses (`is_default_image`; Docker's monitoring tags are in `_DOCKER_MONITORING_IMAGES`). **PostgreSQL and MongoDB are held:** `upgrade.sh` never changes their version (`image_held`), because a new major version can't start on the data volume (MongoDB moves one major at a time, by hand). The held images are `pgvector/pgvector` (and the old `library/postgres`) and `library/mongo`. For stacks dropped from the project, `leftover_definitions` (filesystem only, used by the header) finds their deployed definitions — compose folders no stack in `STACK_ORDER` owns (that directory is the lab's), or quadlet files no stack owns that the lab shipped (`lab_quadlet`: the quadlet directory also holds users' own) — and `collect_leftovers`/`remove_leftovers`/`remove_leftover_volumes` find and remove what they created, never what a current stack uses, or what another quadlet defines or mounts from the quadlet directory; volumes are only deleted one by one after asking (`reset.sh --leftovers`). `lab_quadlet` goes by the first line every file in `quadlets/` must have, `# Managed by ai-engineering-lab: <file name>`; `_AI_ENGINEERING_LAB_RETIRED_QUADLETS` lists only the stacks removed before that line existed. A server gets the line on its next sync or install, so a stack dropped before servers have synced needs entries there too.

**Backup settings** live in `.env` (`BACKUP_DEST`, `MAX_BACKUPS`, `BACKUP_STACKS`, `BACKUP_STATE`, `BACKUP_PG_DUMP`, `BACKUP_DAYS`, `BACKUP_TIMES`, `BACKUP_REMOTE`): `backup_setting <key>` reads one (environment, then `.env`, then `backup_default`), `backup_validate`/`backup_set`/`backup_unset` change them (always validate: the values reach `rsync`/`ssh` commands and systemd units), `backup_oncalendar` turns the days and times into `OnCalendar=` lines. A backup folder holds `<volume>.tar.gz`, `postgresql.sql.gz` and `state.tar.gz` (`BACKUP_STATE_ARCHIVE`, which `backup_dir_has_data` doesn't count as a volume; `restore.sh --state` accepts only its four fixed names). `backup.sh` records every run in `AI_ENGINEERING_LAB_BACKUP_STATUS` (`backup_status_get/set`), which `backup_last_summary` turns into the menu header's Checks entry. `backup-schedule.sh` owns the systemd user units (`BACKUP_UNIT`); after the days or times change, the menu calls `apply`. The off-site copy is rsync over SSH to `BACKUP_REMOTE` (`user@host:/path`, validated by `_REG`-style strict patterns); a failed copy never removes the local backup. The menu is `backup_settings_menu` (all options also work by editing `.env`). See docs/BACKUP.md.

**Server scan:** `scripts/lib-server-profile.sh` (sourced by the library) holds `scan_server` (fills `SCAN`, read-only, no root, no network calls), `server_profile_save`/`server_profile_get` (key=value, parsed, never sourced; keys in `SERVER_PROFILE_KEYS`, bump `SERVER_PROFILE_FORMAT` when their meaning changes) and `server_profile_status` (missing/stale/ok, cheap enough for the header). The menu never scans on its own. `AI_ENGINEERING_LAB_SCAN_ROOT` points `/proc`, `/sys` and `/etc` at a fixture tree in tests. See docs/SERVER-SCAN.md.

**Recommendations:** `scripts/lib-recommend.sh` holds the requirement arrays (`STACK_MIN_RAM_MB`, `STACK_MIN_CPU`, `STACK_DISK_GB`, `STACK_ARCH`, `STACK_GPU`; every catalog stack needs them) and the budget constants. `recommend_stacks` reads only a profile file and the catalog. It recommends nothing: it says per stack whether it fits (`REC_VERDICT`: installed, elsewhere, external, fits, over, unsupported; `REC_HERE` also for stacks the server list puts elsewhere). Never add a hardware threshold elsewhere; the install menus use `load_recommendations` (offers a scan; falls back to catalog order), `rec_overview` and `rec_selectable` (several servers: `rec_capacity_label`/`rec_capacity_candidates`); `default_ollama_model` is the other entry point. gum can't disable a row, so unsupported and planned stacks are only in the overview, and picker labels stay short so they never wrap.

### Dashboard: `dashboard/`

React + TypeScript + Tailwind, built into `localhost/ailab-dashboard` by `images/dashboard/`. No backend, no login, no CDN, no CORS header. It reads only the JSON files and the copy of `docs/` in the volume (`seed_dashboard`). Its Docs tab shows `docs/stacks/<stack>.md` and `docs/access/<stack>.md` (an intro, then `## macOS`, `## Windows`, `## Debian` and `## Fedora`; `<server>` is replaced by the address), so every stack needs both; their contract is in docs/stacks/dashboard.md (`DASHBOARD_SCHEMA`: raise it when a field is removed, renamed or changes meaning, together with `SCHEMA` in `dashboard/src/types.ts`). Other servers push a line-based report (`_status_report`) to `sync-servers.sh --receive-status`; `dashboard_status_json` validates every line and builds the JSON, so never pass a sender's text through. `scripts/status-timer.sh` is the one-minute user timer. `servers.json` is public to the LAN: keep it to the allowlisted scan fields. Check with `npm run build` in `dashboard/` (`npm ci --ignore-scripts`).

### Quadlet Files: `quadlets/<stack>/`

Declarative systemd unit definitions (`*.container`, `*.volume`, `*.network`). Install scripts copy these to `~/.config/containers/systemd/` on the target server, then run `systemctl --user daemon-reload`. Quadlets are processed by the podman quadlet generator into systemd service units automatically.

### Compose Files: `compose/<stack>/`

Docker equivalents of the quadlets — **keep the two in sync** when changing a stack (ports, volumes, env, health checks, image tags). Container, volume (`name:`) and network names must match the quadlets so backups, `migrate.sh` and the `STACK_*` arrays work on both runtimes. Deployed by `stage_stack` to `~/.config/ai-engineering-lab/compose/<stack>/` and run as compose project `<stack>`; any extra override files are listed in that dir's `.compose-files`.

**Shared network:** containers another stack calls also join `ailab-net` (`quadlets/shared/ailab-net.network`, no `[Install]`; an external network in the compose files, created by `compose_cmd … up`). It belongs to no stack: never add it to `STACK_QUADLETS`. Installers get another service's address from `lab_endpoint <stack> <container> <container port> <published port>`, never from a hard-coded `host.containers.internal`.

**Publish address and passwords:** `scripts/lib-access.sh`. `PUBLISH_ADDRESS=` in the conf (unset = every interface, for older installs) is written into deployed definitions by `apply_publish_address` from `stage_stack`; repo files always have the plain `"<host>:<container>"` port form it rewrites. `ensure_publish_address` (from `check_install_prereqs`) chooses it before a server's first install; `network-access.sh` changes it by re-running the installers. Passwords a service stores on first start go through `ensure_real_secret <key> <volume>`. Host-side checks use `probe_host`, not `localhost`.

### Install Scripts: `scripts/install-<stack>.sh`

All follow the same pattern, sharing the boilerplate via `lib-ai-engineering-lab.sh` (see above):
1. `check_install_prereqs <stack>` (runtime checks + the one-active-runtime preflight and port check) + a stack-specific `.env` check where needed
2. `stage_stack "<stack>"`
3. Copy/generate config files into `$(stack_config_dir <stack>)`, or seed volumes via `ensure_stack_volumes` + `engine run … $HELPER_IMAGE`
4. `start_stack "<stack>"`
5. Print access URLs and `print_status_hint "<stack>"`

Beyond that shared skeleton, each script still has real per-stack logic that's deliberately *not* factored out: the dashboard's volume seeding is `seed_dashboard` in the library (because `update.sh` re-seeds it too), `install-llm.sh` pulls and registers the model, `install-object-storage.sh` creates the key and buckets.

### Config Files: `configs/<stack>/`

Static configuration templates for services that need config beyond env vars (Caddyfiles, `litellm-config.yaml`, etc.). Destination depends on the stack, **not** a uniform `$HOME/containers/<stack>/` path:
- `object-storage`, `llm` and `jupyter` copy their `STACK_CONFIG_FILES` into `stack_config_dir` with `copy_stack_config_files` — `~/.config/containers/systemd/` alongside the quadlets under Podman, the stack's compose dir under Docker.
- Never read/write a volume's `Mountpoint` directly — it isn't accessible under rootful Docker; seed volumes through a helper container (as `backup.sh`/`restore.sh`/`migrate.sh` and `volume_write_file` do).

### Environment Variables

Template at `.env.example`. Must be copied to `~/.config/containers/systemd/.env` on the server. All quadlets reference it via `EnvironmentFile=%h/.config/containers/systemd/.env`; compose projects get it as a `.env` symlink (used for both `env_file` and `${VAR}` interpolation). It stays in that directory under Docker too. Contains credentials and cross-server host variables (set automatically by `setup-servers.sh` in multi-server mode). Scripts read single keys from it with `get_env_value` (never `source` it); `backup_dest` uses that for `BACKUP_DEST` (environment first, then `.env`, then `/mnt/backup`).

### Multi-Server Support

Which server runs which stack is in the **server registry**, `AI_ENGINEERING_LAB_SERVERS` (`~/.config/ai-engineering-lab/servers`), one file every server keeps an identical copy of: `serial <n>`, `server <name> <address> <ssh user> <repo path>`, `stack <stack> <server>`. `.ai-engineering-lab.conf` keeps only this machine's `THIS_SERVER=` and `DEPLOYMENT_MODE=` (plus `RUNTIME`/`DOCKER_MODE` and `upgrade-os.sh`'s in-progress `OS_UPGRADE_*` keys); a registry file means multi-server. `load_config` sources the conf and calls `load_registry`, which fills `SERVER_NAMES`, `SERVER_ADDR`/`SERVER_SSH_USER`/`SERVER_REPO`, `STACK_SERVER`, `REGISTRY_SERIAL` and `REGISTRY_SOURCE` (`file`, `legacy` or empty; `REGISTRY_ERROR` when the file can't be read). `parse_registry` is strict and loads nothing on any bad line; every field must match its `_REG_*` pattern (`registry_field_ok`) because names, addresses, users and paths go into SSH commands unquoted — never loosen those patterns. Change it only through `registry_set_server`/`registry_place_stack` then `write_registry` (raises the serial, swaps the file in whole via `install_registry`, drops the old layout keys); never edit `SERVER_*` or write the file directly. After a change and `push_registry` (ssh to every other server: `sync-servers.sh --receive <name>` with the file on stdin; unreachable ones go in install-state as `REGISTRY_UNSYNCED`). `receive_registry` takes a copy only with a higher serial (exit 3 older, 4 same serial but different, 5 this machine is another server, 1 invalid). There is no primary server: anything that changes the registry first calls `check_registry_current`, which asks every other server for its copy (`sync-servers.sh --print`) and refuses when one is newer or differs at the same serial (unreachable ones are only noted; it sets `REGISTRY_HIGHEST_SERIAL`); `setup-servers.sh` (edit), `migrate.sh` (before stopping anything), `servers.sh add/remove` all do. `sync-servers.sh --force` settles a conflict by saving this copy above the highest serial seen. `servers.sh` adds a server (`registry_set_server`, then probes it with `servers.sh --probe`, i.e. `server_probe`: `serial`, `mode`, `this`, `runtime`, `stack <stack> <state>` lines; refuses one that is another server in a list, `--force` skips an unreachable one) and removes one (`registry_remove_server`, refused while stacks are placed on it unless `--unplace`; never this server). `servers.sh status` flags stacks running on a server they aren't placed on. `scripts/lib-placement.sh` proposes the placement from one scan per server (`fetch_server_profile` → `AI_ENGINEERING_LAB_SERVER_PROFILES`, `propose_placement` → `PLACE`/`PLACE_WHY`; installed and already placed stacks stay) and, from `CROSS_CALLS`, the ports needed between servers (`offer_cross_server_ports`: UFW rules from the caller's address only; add a `CROSS_CALLS` line when a stack starts calling another). Since those SSH calls use `BatchMode`, setup, join and `servers.sh add` put keys in place first (`ensure_ssh_access`, and `link_server` for both directions; both only prompt with a terminal). `setup-servers.sh` defines the servers (first server), joins (`fetch_registry` + `receive_registry`) or places stacks on servers; re-placing a stack only changes the record, so it refuses that for a stack installed here (moving one with its data is `migrate.sh`). Prompts for registry fields go through `ask_registry_field`. Older versions kept the layout in the conf as `SERVER_COUNT`/`SERVER_<n>_NAME/IP/STACKS`; `_registry_from_legacy` still reads it (serial 0, SSH user and repo guessed) until the registry is first written. Accessors: `is_local_stack`, `get_stack_host`, `server_of_stack`, `stacks_on_server`, `this_server_listed`, `server_ssh`. **The list follows installs:** `registry_multi_file` tests for multi-server with a registry file. `save_placements <stack>=<server>…` (empty server = off the list) is for changes that follow an install, removal or fix (the menu, `destroy.sh`, `servers.sh fix`); `setup-servers.sh`, `servers.sh add/remove` and `migrate.sh` change the list through `registry_place_stack`/`registry_remove_server` + `write_registry`. It reloads the file, skips per-server stacks and entries that already match, runs `check_registry_current`, writes once and pushes; failure leaves the file untouched. `placement_mismatches` reads `STACK_SERVER`, `PEER_STATE` and `PEER_ANSWERED` only (callers fill them: `probe_other_stacks`, then this server's own states) and prints `fixable|several|duplicate|unknown <stack> <placed|-> <servers>` lines; `servers.sh fix` and the menu's Servers section use it. The menu's `confirm_placement` runs before an install (a fresh probe; `PLACE_AFTER`) and `place_stack_here` after the installer exits 0 (`run_step` leaves its status in `STEP_RC`); "Delete everything" and `destroy.sh` call `drop_placements_here`. Installers, `destroy_stack`, `start-fresh.sh`, `reset.sh` and `switch-runtime.sh` don't change placements; `migrate.sh` records its own move in the list. The menu runs an installer with `AI_ENGINEERING_LAB_PLACEMENT_HANDLED=1` (that process only), which silences `check_server_hint`. Different servers may run different runtimes; `migrate.sh` streams volumes through helper containers on both ends, so it works across them, and records the move in the registry.

## Bash Conventions

- All executable scripts use `set -euo pipefail` (strict mode) — except `lib-ai-engineering-lab.sh`, which is sourced rather than run, so it deliberately omits it to avoid killing the parent shell on an unrelated error.
- CSV values are parsed with `IFS=',' read -ra arr <<< "$var"`
- Bash 4+ associative arrays are used throughout
- Theme: Catppuccin Macchiato palette via ANSI 256-color codes and gum env vars (e.g., `GUM_CHOOSE_SELECTED_FOREGROUND`)
- Scripts are written for Ubuntu 24.04 / bash 5 — macOS bash (3.x) is not supported
- Style rules (indent, tests, quoting, stderr, the `grep -q` pipeline rule, file comments) are in CONTRIBUTING.md "Shell style".
