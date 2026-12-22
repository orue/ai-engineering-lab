# Developer reference

Internals of the bash scripts: the functions, arrays and mechanisms behind the menu, the library, the dashboard, the compose files and the multi-server registry.
[CLAUDE.md](../CLAUDE.md) holds the rules that must not break and links here for the detail; [ARCHITECTURE.md](ARCHITECTURE.md) is the design overview; [CONTRIBUTING.md](../CONTRIBUTING.md) says how to change the project.

## Entry Point: `ai-engineering-lab.sh`

### The menu

- The interactive menu lives in `ai-engineering-lab.sh` at the project root. It resolves its own path with `readlink -f`, so it runs from any directory or through a symlink.
- `scripts/install.sh` is a deprecated shim that `exec`s it.
- The menu's entries, help text and destructive markers are all in its `MENU` array (`key|label|help`). `handle_action` maps keys to actions.
- The menu opens straight in with no blocking checks. Keep it that way: problems show up as header hints.
- When you add, rename or remove a menu option, update the table in docs/MENU.md too.
- The version is in `VERSION`.
- Sub-scripts run through `run_step`, so a failure or Ctrl+C returns to the menu.
- Theme: Catppuccin Macchiato palette via ANSI 256-color codes and gum env vars (e.g., `GUM_CHOOSE_SELECTED_FOREGROUND`).

### gum auto-install

- The one exception to "no blocking checks" is gum. When it is missing, output is a terminal, `AI_ENGINEERING_LAB_NO_GUM` is unset and apt is available, `auto_install_gum` runs `install-gum.sh --yes` once and `exec`s the menu again with `AI_ENGINEERING_LAB_GUM_RESTARTED=1`.
- If that fails or is cancelled it leaves `~/.config/ai-engineering-lab/gum-auto-install-failed` and never retries on its own.
- `install-gum.sh` is all or nothing: it removes the apt source and key it added if the install fails or is interrupted.

### Screen sections and the pinned header

- The screen has four labeled sections: Host, Runtime, Checks, Services. An empty section keeps its label.
- Host and Runtime are part of the **pinned header**.
  - `render_header` builds 6 lines: the AI-LAB banner in a rounded 80-column frame, or a compact one-line label under 80 columns or without UTF-8. It builds them from the `HI_*` values.
  - `collect_header_info` queries the `HI_*` values live each time the main menu is shown and keeps them for redraws in between.
  - `draw_header` starts each screen: it clears, draws the header and sets a terminal scroll region (`tput csr`) under it so everything else scrolls below.
  - `repaint_header` redraws it in place after a resize (`WINCH` trap) or a step that may have reset the region.
  - An `EXIT` trap (`restore_terminal`) always resets the region.
  - Steps that trap INT must call `default_int_trap` afterwards, not `trap - INT`.
  - Prompts wait with `read -t 1` in a loop so the resize trap can run.
- The header is not pinned (`STICKY=false`) when output isn't a terminal, `tput csr` is unsupported, the terminal is under 20 rows, or `AI_ENGINEERING_LAB_NO_STICKY` is set.
- While pinned, `AI_ENGINEERING_LAB_ROWS` (exported) is the height below the header.
  - `ui_max_height` caps every gum list to it, because a list taller than the region garbles gum's redraw.
  - Pass `--height` from it to any new `gum choose`/`gum filter`.
- Use `apt-get`, not `apt` (its progress bar resets the scroll region).
- Checks and Services print below the header via `hdr_line`/`hdr_more`, so the label column and alignment never change.
- The Runtime header (`hv_runtime`) shows only Docker, with its status dot and mode, dropping the mode and patch version to fit. It is empty before setup.

### Service states

- Service states for the header and submenus come from one batched live query per screen (`refresh_states`: `docker ps`). Never use per-service calls or stored config; keep startup fast.
- When the query can't run (`runtime_status` isn't `ok`), states are *unknown* with a reason (`STATES_KNOWN`/`STATES_REASON`), not "nothing installed".
- Listing screens guard with `states_or_explain`.

### Runtime setup and entries

- "Install a stack" and "Install all" start with `prepare_install_runtime`.
  - With no runtime recorded it offers Docker setup: `set_up_docker` runs `setup-docker.sh` through `run_runtime_setup`, and `reload_runtime_config` re-reads the record.
  - Afterwards it only checks the recorded runtime and offers to finish a half-done setup.
- `menu_entry_shown` decides the Container runtime entries:
  - "Set up Docker" (`rt_setup`) only while no runtime is recorded or Docker is missing.
  - "Check / repair runtime" (`rt_check`) and "Update runtime packages" (`rt_update`) once a runtime is recorded.
  - "Remove runtime" (`rt_remove_menu`, also in the Uninstall / Reset submenu) is shown while `runtime_removable`. It is refused while stacks are installed.
- When the record is cleared the menu `exec`s itself again.

## Central Library: `scripts/lib-ai-engineering-lab.sh`

The single source of truth for stack metadata and the runtime abstraction.
The nine built-in stacks are defined in this library; every other stack is defined in its own `scripts/stacks/<stack>.sh` (see CONTRIBUTING.md "Adding a stack").
Adding or changing a built-in stack means editing the arrays here; a stack file sets the same arrays for itself.

### Stack files

- Every stack other than the nine built-in ones is `scripts/stacks/<stack>.sh`.
  - It sets its own keys in the arrays below (and `lib-recommend.sh`'s, and `CROSS_CALLS`).
  - It may define `write_<stack>_env` and `register_<stack>_in_litellm` (adds its model to the deployed `litellm-config.yaml` whenever the llm stack's config is copied).
- The library sources the stack files after every array is declared and before anything derived from `STACK_ORDER`.
- `STACK_STATUS` `available` adds the stack to `STACK_ORDER` before dashboard; `planned` adds it to `PLANNED_STACKS`. Both are ordered by `STACK_PHASE`, then name.
- `AI_ENGINEERING_LAB_STACKS_DIR` overrides the folder. In tests use `no_stack_files`, or `fixture_stack_files` for the planned stacks frozen in `tests/fixtures/stacks/`.
- A stack PR edits only files with its name in the path (CONTRIBUTING.md "Adding a stack"). Spelling goes in a `cspell:words` comment and the changelog entry in `changelog.d/<stack>.md`.

### Stack arrays and catalog

- `STACK_ORDER`: the installable stacks, in display order.
- `PLANNED_STACKS` (+ `PLANNED_STACK_NAMES`) are catalog-only stacks with no installer yet: catalog.sh and the dashboard list them, nothing else knows them. Every stack also has `STACK_STATUS`, `STACK_WEB_UI`, `STACK_BOOKS` and `STACK_BUILD`.
- Catalog arrays, required for every stack in either list (a test checks):
  - `STACK_RAM_MB`
  - `STACK_PHASE` (1-database … 6-mlops, or platform)
  - `STACK_DEPENDS`
  - `STACK_ROLE` (data|ai|platform)
  - `STACK_SKILLS`
  - `STACK_CLOUD_EQUIV`
  - `STACK_DOCS_URL`
  - `STACK_SUMMARY`
- Catalog helpers:
  - `catalog_stacks`, `catalog_name`
  - `stack_deps_resolved` (dependencies first, then `STACK_ORDER`; fails on a cycle or unknown stack)
  - `stack_deps_missing`
  - `stacks_ram_total`
  - `host_ram_mb` (`AI_ENGINEERING_LAB_HOST_RAM_MB` overrides)
- `STACK_NAMES`, `STACK_DESCRIPTIONS`: UI text.
- `STACK_SERVICES`: CSV of service names (`ailab-<name>.service`; the container is the stem).
- `STACK_VOLUMES`: CSV of volume names.
- `STACK_NETWORKS`: CSV of the networks the stack itself owns (the non-external `name:` values in its compose files). The shared `ailab-net` is never listed. `destroy_stack`, `reset.sh` and the leftovers scan find a stack's networks here.
- `STACK_IMAGES`: CSV of container images.
- `STACK_SCRIPTS`: path to the installer script.
- `STACK_CONFIG_FILES`: CSV of config files copied from `configs/<stack>/` into `stack_config_dir` by `copy_stack_config_files` (install and `update.sh`; removed on destroy).
- `SERVICE_INFO`, `SERVICE_UFW_PORTS`: ports and firewall rules.
- Container, volume and network names are all prefixed `ailab-`; stack keys are not.
- A stack with `STACK_BUILD` has its image built on the server: `images/<stack>/`, context `STACK_BUILD_CONTEXT` when the source is elsewhere, `build_stack_image`/`ensure_stack_image`. `upgrade.sh` skips `localhost/` images.

### Runtime abstraction

Every script goes through it instead of calling `docker` or `systemctl` directly.

#### Recording the runtime

- `AI_ENGINEERING_LAB_RUNTIME` is `docker` or empty (before setup). It comes only from `RUNTIME=` in `.ai-engineering-lab.conf`, never autodetected.
- `DOCKER_MODE=` records rootful or rootless. `_RECORDED_DOCKER_MODE` is the raw record; `recorded_docker_mode` falls back to `detect_docker_mode`.
- `runtime_chosen` tests for a record.
- `runtime_unsupported` is true for `RUNTIME=podman`. `runtime_status` reports it as `unsupported`, and `refuse_podman_record` turns it into an exit 1 with the move-to-Docker instructions. `refuse_podman_record` is called first by `setup-docker.sh`, `uninstall-runtime.sh`, `reset.sh`, `restore.sh`, `upgrade-os.sh`, `network-access.sh` and `backup-schedule.sh`.
- `set_config_value`/`get_config_value`/`unset_config_value` edit single keys.
- `save_runtime_config` re-writes the runtime keys after code that regenerates the whole file (`setup-servers.sh`, `migrate.sh`). It records nothing before setup.
- `record_runtime_setup [mode]` is called only by `setup-docker.sh`: it records `DOCKER_MODE` and sets `RUNTIME=docker` when nothing is recorded.
- `refuse_docker_mode_change` stops a rootful↔rootless change of an installed Docker.
- `runtime_installed`/`runtime_version` ignore Podman's `podman-docker` shim.

#### Install state and uninstall

- `get_state`/`set_state`/`unset_state` edit `~/.config/ai-engineering-lab/install-state`. `setup-docker.sh` records there what it changed on the host (lingering, docker group, AppArmor profile, subuids) so `uninstall-runtime.sh` undoes only those.
- `uninstall-runtime.sh` sets `RUNTIME_REMOVAL_INCOMPLETE=docker` there before changing anything, and clears it (and `RUNTIME=`) only once verification passes (`runtime_removal_pending`).
- It keeps `.env`/`.ai-engineering-lab.conf` by copying them to `AI_ENGINEERING_LAB_SETTINGS_STASH` and back.
- The library's `restore_settings_stash` puts back anything an interrupted run left there before it reads the record. A stashed file that differs from the present one moves to `AI_ENGINEERING_LAB_SETTINGS_BACKUPS`, which `report_settings_backups` names on every load.

#### Units, prerequisites and status

- `runtime_units`/`runtime_running` give Docker's systemd units (daemon/socket/containerd, or the rootless user unit) and whether it runs.
- `foreign_docker_host` finds a DOCKER_HOST the lab didn't set (captured at load as `AI_ENGINEERING_LAB_FOREIGN_DOCKER_HOST`).
- `check_install_prereqs [stack]` checks the compose plugin, the daemon, lingering (rootless) and leftovers of retired stacks (Docker installed/reachable + lingering where needed). It then runs `runtime_preflight [stack]`: a warning for a foreign `DOCKER_HOST`, and exit 1 when the stack's ports are taken (`check_stack_ports`).
- `ensure_runtime_running` offers to start a stopped Docker (`AI_ENGINEERING_LAB_ASSUME_YES=1` without a tty).
- `runtime_status` is a cheap "can we query the runtime" check. Values: ok/not-chosen/unsupported/missing/daemon-down/needs-sudo/no-user-systemd. `missing` means the recorded Docker isn't installed.
- `runtime_problem` prints the error and fix shown in the header, Checks and scripts.
- `require_runtime` exits 1 on a `runtime_problem` (not-chosen/unsupported/missing). `check_install_prereqs` calls it.
- `exit_if_no_runtime "<verb>"` lets maintenance scripts exit 0 with a note before setup, and fails like `require_runtime` otherwise.
- `runtime_query_problem` goes further and asks Docker (through sudo when rootful Docker needs it). `require_reachable_runtime` exits 1 on it.
- `destroy.sh` and `reset.sh` (except `--dry-run`, which warns) use these before removing anything, so an unanswered query is never read as "nothing there".
- `reset.sh` never prunes except with `--full` (which runs `docker system prune -a --volumes` and `docker volume prune -a`). Otherwise it removes only what the stack definitions name.

#### The engine and the Docker endpoint

- `engine …` runs the active CLI: `sudo docker` for rootful Docker until the docker group applies, and it sets `DOCKER_HOST` for rootless.
- Scripts that delete or overwrite call `use_lab_docker_endpoint` first: `reset.sh`, `uninstall-runtime.sh`, `destroy.sh`, `start-fresh.sh`, `restore.sh`, `backup.sh`, `migrate.sh`.
  - The menu runs its deletions through `on_lab_docker`, a subshell, so the menu process is never pinned.
  - It drops a foreign `DOCKER_HOST`, any `DOCKER_CONTEXT`/current context and `DOCKER_TLS*`.
  - It pins the system socket (rootful; `engine` adds `-H` under sudo so root's own context can't apply) or the rootless socket.
  - It exports `_AI_ENGINEERING_LAB_DOCKER_HOST` so children don't see it as foreign.
- `runtime_query_problem` also requires `engine_identity_problem` to be empty: `docker version` lists a component named `Engine` and none "Podman Engine". So Podman or an unconfirmed answer is refused.
- `reset.sh` (again before `--full`) and `uninstall-runtime.sh` (before the prune) check it too. With the daemon stopped, the uninstall skips the prune.

#### Host helpers

`check_supported_os`, `installed_packages`, `write_docker_apt_source`, the `*_PACKAGES` arrays.

### Services and stack lifecycle

- A *service* (e.g. `ailab-postgres.service`) is the container of the same stem: `service_state` (running/stopped/not-installed), `service_ctl start|stop|restart`, `container_health`.
- Stack lifecycle:
  - `stage_stack`: copy compose files + `.env` symlink.
  - `start_stack`.
  - `apply_stack`: pick up new definitions/images.
  - `ensure_stack_volumes`: before seeding.
  - `compose_cmd <stack> …`.
  - `stack_config_dir <stack>`: the stack's compose folder, where config files go.
  - `copy_stack_config_files <stack>`: copies `STACK_CONFIG_FILES` from `configs/<stack>/`.
  - `seed_dashboard`: a fresh `catalog.json` into the `dashboard-app` volume. Used by `install-dashboard.sh`, `update.sh` and `apply_registry_here`.
  - `write_dashboard_status` / `refresh_dashboard_status`: `status.json` and `servers.json`, from the batched `refresh_states`, into the same volume, or this server's report over SSH to the one the dashboard is on (see Dashboard below). The menu's `handle_action`, every installer, `health.sh` and `update.sh` call the quiet one.
  - `print_status_hint`.
- Installer helpers:
  - `ensure_env_value`/`ensure_env_secret`: add a key to `.env` only when unset, so older servers pick it up.
  - `wait_for_container`.
  - `gpu_present`/`gpu_ready`/`gpu_apply` (`compose.gpu.yaml` listed in `.compose-files`).
  - `volume_write_file`: stdin into a volume through the helper container.
  - `pg_exec`.
  - `ensure_pg_database <name> <password .env key>`: role and database of that name.
- `refresh_states`, `all_service_units` and `remove_stack_keep_data` live in the library too (the menu and `start-fresh.sh` share them).

### UI wrappers

- `ui_choose`, `ui_confirm`, `ui_spin`, `ui_input`, `ui_header`, `ui_success/warning/error` use `gum` when available and fall back to plain bash otherwise.
- `AI_ENGINEERING_LAB_NO_GUM=1` forces plain.
- Colors are blanked when `NO_COLOR` is set, `TERM=dumb`, or stdout is not a terminal.

### Teardown, image pins and leftovers

- `destroy_stack <stack>` is an idempotent teardown: compose project, containers, compose dir, copied config files, networks, volumes, images.
  - It carries on past failures, names what is left and returns 2, so callers looping over stacks must handle the status.
  - It is shared by `destroy.sh`, `reset.sh` and the menu's "Remove a stack".
- **Image pins:** `upgrade.sh` never edits tracked files (that made `git pull` on the server conflict).
  - It records each chosen version in `~/.config/ai-engineering-lab/image-pins` (`<repo ref> <chosen ref>` per line, via `set_image_pin`).
  - It rewrites only the lab's deployed definitions (`deployed_stack_files`: the YAML in the stacks' compose folders; never the user's own files).
  - The library maps `STACK_IMAGES` through the pins when it loads (`pin_stack_images`).
  - `stage_stack` applies them to every file it deploys (`apply_image_pins`).
  - `update.sh` runs `compose pull` and `up -d` on the deployed files.
  - Bumping a default tag is a normal repo change: commit the new tag in the compose file and `STACK_IMAGES`. A server's older pin then matches no default and is ignored: `pinned_image`, `pin_default_of` and `apply_image_pins` only honor pins whose default the repo still uses (`is_default_image`).
- **PostgreSQL and MongoDB are held:** `upgrade.sh` never changes their version (`image_held`), because a new major version can't start on the data volume (MongoDB moves one major at a time, by hand). The held images are `pgvector/pgvector` (and the old `library/postgres`) and `library/mongo`.
- **Leftovers of stacks dropped from the project:**
  - `leftover_definitions` (filesystem only, used by the header) finds their deployed definitions: compose folders no stack in `STACK_ORDER` owns (that directory is the lab's), plus folders from before the `ailab-` names (`_retired_compose_dir`).
  - `collect_leftovers`/`remove_leftovers`/`remove_leftover_volumes` find and remove what they created, never what a current stack uses.
  - Volumes are only deleted one by one after asking (`reset.sh --leftovers`).

### Backup settings

- Settings live in `.env`: `BACKUP_DEST`, `MAX_BACKUPS`, `BACKUP_STACKS`, `BACKUP_STATE`, `BACKUP_PG_DUMP`, `BACKUP_DAYS`, `BACKUP_TIMES`, `BACKUP_REMOTE`.
- `backup_setting <key>` reads one: environment, then `.env`, then `backup_default`.
- `backup_validate`/`backup_set`/`backup_unset` change them. Always validate: the values reach `rsync`/`ssh` commands and systemd units.
- `backup_oncalendar` turns the days and times into `OnCalendar=` lines.
- A backup folder holds `<volume>.tar.gz`, `postgresql.sql.gz` and `state.tar.gz` (`BACKUP_STATE_ARCHIVE`, which `backup_dir_has_data` doesn't count as a volume). `restore.sh --state` accepts only its four fixed names.
- `backup.sh` records every run in `AI_ENGINEERING_LAB_BACKUP_STATUS` (`backup_status_get/set`), which `backup_last_summary` turns into the menu header's Checks entry.
- `backup-schedule.sh` owns the systemd user units (`BACKUP_UNIT`). After the days or times change, the menu calls `apply`.
- The off-site copy is rsync over SSH to `BACKUP_REMOTE` (`user@host:/path`, validated by `_REG`-style strict patterns). A failed copy never removes the local backup.
- The menu is `backup_settings_menu`. All options also work by editing `.env`.
- See docs/BACKUP.md.

### Server scan

- `scripts/lib-server-profile.sh` (sourced by the library) holds:
  - `scan_server`: fills `SCAN`; read-only, no root, no network calls.
  - `server_profile_save`/`server_profile_get`: key=value, parsed, never sourced. Keys are in `SERVER_PROFILE_KEYS`; bump `SERVER_PROFILE_FORMAT` when their meaning changes.
  - `server_profile_status`: missing/stale/ok, cheap enough for the header.
- The menu never scans on its own.
- `AI_ENGINEERING_LAB_SCAN_ROOT` points `/proc`, `/sys` and `/etc` at a fixture tree in tests.
- See docs/SERVER-SCAN.md.

### Recommendations

- `scripts/lib-recommend.sh` holds the requirement arrays (`STACK_MIN_RAM_MB`, `STACK_MIN_CPU`, `STACK_DISK_GB`, `STACK_ARCH`, `STACK_GPU`; every catalog stack needs them) and the budget constants.
- `recommend_stacks` reads only a profile file and the catalog. It recommends nothing: it says per stack whether it fits (`REC_VERDICT`: installed, elsewhere, external, fits, over, unsupported; `REC_HERE` also for stacks the server list puts elsewhere).
- Never add a hardware threshold elsewhere.
- The install menus use `load_recommendations` (offers a scan; falls back to catalog order), `rec_overview` and `rec_selectable` (several servers: `rec_capacity_label`/`rec_capacity_candidates`). `default_ollama_model` is the other entry point.
- gum can't disable a row, so unsupported and planned stacks are only in the overview, and picker labels stay short so they never wrap.

## Dashboard: `dashboard/`

- React + TypeScript + Tailwind, built into `localhost/ailab-dashboard` by `images/dashboard/`.
- No backend, no login, no CDN, no CORS header. It reads only the JSON files and the copy of `docs/` in the volume (`seed_dashboard`).
- Its Docs tab shows `docs/stacks/<stack>.md` and `docs/access/<stack>.md` (an intro, then `## macOS`, `## Windows`, `## Debian` and `## Fedora`; `<server>` is replaced by the address), so every stack needs both.
- The contract is in docs/stacks/dashboard.md (`DASHBOARD_SCHEMA`). Raise it when a field is removed, renamed or changes meaning, together with `SCHEMA` in `dashboard/src/types.ts`.
- Other servers push a line-based report (`_status_report`) to `sync-servers.sh --receive-status`. `dashboard_status_json` validates every line and builds the JSON, so never pass a sender's text through.
- `scripts/status-timer.sh` is the one-minute user timer.
- `servers.json` is public to the LAN: keep it to the allowlisted scan fields.
- Check with `npm run build` in `dashboard/` (`npm ci --ignore-scripts`).

## Compose Files: `compose/<stack>/`

- The definition of each stack.
- Container, volume (`name:`) and network names are prefixed `ailab-` and must match `STACK_SERVICES`, `STACK_VOLUMES` and `STACK_NETWORKS` so backups, `migrate.sh` and destroy/reset find them.
- Deployed by `stage_stack` to `~/.config/ai-engineering-lab/compose/<stack>/` and run as compose project `<stack>`. Any extra override files are listed in that dir's `.compose-files`.

### Shared network

- Containers another stack calls also join `ailab-net`: an external network in the compose files, created by `compose_cmd … up` through `ensure_shared_network`.
- It belongs to no stack: never add it to `STACK_NETWORKS`.
- Installers get another service's address from `lab_endpoint <stack> <container> <container port> <published port>`, never by hard-coding `host.containers.internal` as another service's address.

### Publish address and passwords

- `scripts/lib-access.sh` holds them.
- `PUBLISH_ADDRESS=` in the conf (unset = every interface, for older installs) is written into deployed definitions by `apply_publish_address` from `stage_stack`. Repo files always have the plain `"<host>:<container>"` port form it rewrites.
- `ensure_publish_address` (from `check_install_prereqs`) chooses it before a server's first install. `network-access.sh` changes it by re-running the installers.
- Passwords a service stores on first start go through `ensure_real_secret <key> <volume>`.
- Host-side checks use `probe_host`, not `localhost`.

## Install Scripts: `scripts/install-<stack>.sh`

All follow the same pattern, sharing the boilerplate via `lib-ai-engineering-lab.sh` (see above):

1. `check_install_prereqs <stack>` (runtime checks + the one-active-runtime preflight and port check) + a stack-specific `.env` check where needed.
2. `stage_stack "<stack>"`.
3. Copy/generate config files into `$(stack_config_dir <stack>)`, or seed volumes via `ensure_stack_volumes` + `engine run … $HELPER_IMAGE`.
4. `start_stack "<stack>"`.
5. Print access URLs and `print_status_hint "<stack>"`.

Beyond that shared skeleton, each script still has real per-stack logic that's deliberately *not* factored out:

- The dashboard's volume seeding is `seed_dashboard` in the library (because `update.sh` re-seeds it too).
- `install-llm.sh` pulls and registers the model.
- `install-object-storage.sh` creates the key and buckets.

## Config Files: `configs/<stack>/`

- Static configuration templates for services that need config beyond env vars, for example `configs/llm/litellm-config.yaml`, `configs/object-storage/garage.toml`, `configs/monitoring/prometheus.yml`, `configs/jupyter/ailab_storage.py` and the `*.env` files.
- Every stack with `STACK_CONFIG_FILES` gets those files copied from `configs/<stack>/` into `stack_config_dir` (the stack's compose dir) by `copy_stack_config_files`, on install and in `update.sh`. The built-in stacks set `STACK_CONFIG_FILES` in the library; the others set it in `scripts/stacks/<stack>.sh`. The files are removed on destroy.
- Never read/write a volume's `Mountpoint` directly: it isn't accessible under rootful Docker. Seed volumes through a helper container, as `backup.sh`/`restore.sh`/`migrate.sh` and `volume_write_file` do.

## Environment Variables

- Template at `.env.example`. It must be copied to `~/.config/containers/systemd/.env` on the server.
- Compose projects get it as a `.env` symlink (used for both `env_file` and `${VAR}` interpolation).
- The folder keeps its name for existing servers, which set it up when the project ran on Podman. `.ai-engineering-lab.conf` lives there too.
- It contains credentials and cross-server host variables (set automatically by `setup-servers.sh` in multi-server mode).
- Scripts read single keys from it with `get_env_value` (never `source` it). `backup_dest` uses that for `BACKUP_DEST`: environment first, then `.env`, then `/mnt/backup`.

## Multi-Server Support

### The registry

- Which server runs which stack is in the **server registry**, `AI_ENGINEERING_LAB_SERVERS` (`~/.config/ai-engineering-lab/servers`). Every server keeps an identical copy. Its lines: `serial <n>`, `server <name> <address> <ssh user> <repo path>`, `stack <stack> <server>`.
- `.ai-engineering-lab.conf` keeps only this machine's `THIS_SERVER=` and `DEPLOYMENT_MODE=` (plus `RUNTIME`/`DOCKER_MODE` and `upgrade-os.sh`'s in-progress `OS_UPGRADE_*` keys). A registry file means multi-server.
- `load_config` sources the conf and calls `load_registry`, which fills `SERVER_NAMES`, `SERVER_ADDR`/`SERVER_SSH_USER`/`SERVER_REPO`, `STACK_SERVER`, `REGISTRY_SERIAL` and `REGISTRY_SOURCE` (`file`, `legacy` or empty; `REGISTRY_ERROR` when the file can't be read).
- `parse_registry` is strict and loads nothing on any bad line. Every field must match its `_REG_*` pattern (`registry_field_ok`), because names, addresses, users and paths go into SSH commands unquoted. Never loosen those patterns.
- Change it only through `registry_set_server`/`registry_place_stack` then `write_registry` (raises the serial, swaps the file in whole via `install_registry`, drops the old layout keys). Never edit `SERVER_*` or write the file directly.
- Older versions kept the layout in the conf as `SERVER_COUNT`/`SERVER_<n>_NAME/IP/STACKS`. `_registry_from_legacy` still reads it (serial 0, SSH user and repo guessed) until the registry is first written.
- Accessors: `is_local_stack`, `get_stack_host`, `server_of_stack`, `stacks_on_server`, `this_server_listed`, `server_ssh`.

### Copying and checking the registry

- After a change, `push_registry` copies it to every other server over ssh: `sync-servers.sh --receive <name>` with the file on stdin. Unreachable ones go in install-state as `REGISTRY_UNSYNCED`.
- `receive_registry` takes a copy only with a higher serial. Exit codes: 3 older, 4 same serial but different, 5 this machine is another server, 1 invalid.
- There is no primary server. Anything that changes the registry first calls `check_registry_current`.
  - It asks every other server for its copy (`sync-servers.sh --print`) and refuses when one is newer or differs at the same serial.
  - Unreachable ones are only noted. It sets `REGISTRY_HIGHEST_SERIAL`.
  - `setup-servers.sh` (edit), `migrate.sh` (before stopping anything) and `servers.sh add/remove` all call it.
- `sync-servers.sh --force` settles a conflict by saving this copy above the highest serial seen.

### Managing servers

- `servers.sh` adds a server: `registry_set_server`, then it probes the server with `servers.sh --probe`, i.e. `server_probe`, which prints `serial`, `mode`, `this`, `runtime` and `stack <stack> <state>` lines. It refuses one that is another server in a list; `--force` skips an unreachable one.
- `servers.sh` removes one with `registry_remove_server`. This is refused while stacks are placed on it unless `--unplace`, and never for this server.
- `servers.sh status` flags stacks running on a server they aren't placed on.
- `setup-servers.sh` defines the servers (first server), joins (`fetch_registry` + `receive_registry`) or places stacks on servers. Re-placing a stack only changes the record, so it refuses that for a stack installed here (moving one with its data is `migrate.sh`).
- Prompts for registry fields go through `ask_registry_field`.
- Since the SSH calls use `BatchMode`, setup, join and `servers.sh add` put keys in place first: `ensure_ssh_access`, and `link_server` for both directions. Both only prompt with a terminal.

### Placement

- `scripts/lib-placement.sh` proposes the placement from one scan per server: `fetch_server_profile` → `AI_ENGINEERING_LAB_SERVER_PROFILES`, `propose_placement` → `PLACE`/`PLACE_WHY`. Installed and already placed stacks stay.
- From `CROSS_CALLS` it works out the ports needed between servers (`offer_cross_server_ports`: UFW rules from the caller's address only). Add a `CROSS_CALLS` line when a stack starts calling another.
- **The list follows installs.** `registry_multi_file` tests for multi-server with a registry file.
  - `save_placements <stack>=<server>…` (empty server = off the list) is for changes that follow an install, removal or fix: the menu, `destroy.sh`, `servers.sh fix`. It reloads the file, skips per-server stacks and entries that already match, runs `check_registry_current`, writes once and pushes. Failure leaves the file untouched.
  - `setup-servers.sh`, `servers.sh add/remove` and `migrate.sh` change the list through `registry_place_stack`/`registry_remove_server` + `write_registry`.
  - `placement_mismatches` reads `STACK_SERVER`, `PEER_STATE` and `PEER_ANSWERED` only (callers fill them: `probe_other_stacks`, then this server's own states). It prints `fixable|several|duplicate|unknown <stack> <placed|-> <servers>` lines; `servers.sh fix` and the menu's Servers section use it.
  - The menu's `confirm_placement` runs before an install (a fresh probe; `PLACE_AFTER`) and `place_stack_here` after the installer exits 0 (`run_step` leaves its status in `STEP_RC`).
  - "Delete everything" and `destroy.sh` call `drop_placements_here`.
  - Installers, `destroy_stack`, `start-fresh.sh` and `reset.sh` don't change placements. `migrate.sh` records its own move in the list.
  - The menu runs an installer with `AI_ENGINEERING_LAB_PLACEMENT_HANDLED=1` (that process only), which silences `check_server_hint`.
- `migrate.sh` streams volumes through helper containers on both ends and records the move in the registry.
