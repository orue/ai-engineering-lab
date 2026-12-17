# Unit test plan

One chunk per session. Status is `todo` or `done`; take the first `todo`. **All chunks are done;** open work is under [Bugs](#bugs) and [Observations to check](#observations-to-check).

## Scope

Unit tests here cover what stubs can show reliably: that the stack definitions agree, that settings files are edited correctly, and that code which deletes or restores data touches only what it should.

They can't show that a stack starts, a quadlet is valid or a restore works on a real server. Everything else, including the menu, install, update, setup, migration, runtime switch and uninstall, is tested [on a server](../CONTRIBUTING.md#testing-on-a-server). Don't add chunks for those without agreeing it first.

## Doing a chunk

1. Read the chunk's **Sources** and [`helpers.bash`](helpers.bash), nothing else. Line numbers are hints; find functions by name.
2. Write `tests/unit/<file>.bats`. Cover the **Cover** list, adding cases the code suggests.
3. `./tests/run.sh` must pass. Run `shellcheck` on new `.bats`/`.bash` files, and cspell (`npx --yes cspell@10.5.2 --config cspell.json --no-progress .`); add new words to `cspell.json`.
4. If a test finds a real bug, don't fix the code: `skip` the test with the reason and add it to [Bugs](#bugs).
5. Update this file (status, notes for the next session) and commit as `test(<scope>): <summary>`.
6. Running low on context: stop at a clean point, record what's left under the chunk, commit.

## Chunks

| # | Chunk | Test file | Status |
|---|---|---|---|
| 1 | Stack data consistency | `stack-data.bats` | done |
| 2 | CI and docs | — | done |
| 3 | Stack teardown | `destroy-stack.bats` | done |
| 4 | Leftovers | `leftovers.bats` | done |
| 5 | Destroy and reset | `reset.bats` | done |
| 6 | Backup and restore | `backup-restore.bats` | done |
| 7 | Settings files | `settings.bats` | done |
| 8 | Image pins | `image-pins.bats` | done |
| 9 | Server registry | `servers.bats` | done |
| 10 | Managing servers | `manage-servers.bats` | done |

`lib` below means `scripts/lib-ai-engineering-lab.sh`.

### 1. Stack data consistency

- **Sources:** lib 74–164 and 363–396; `quadlets/`, `compose/`, `configs/`.
- **Cover:** every stack has every array entry; listed quadlets, config files and install scripts exist, and nothing in `quadlets/<stack>/` is unlisted; `.container` images match `STACK_IMAGES` and compose images; container, volume and network names match between quadlets, compose and the arrays (cAdvisor replaces podman-exporter under Docker); published ports match `SERVICE_INFO` and `SERVICE_UFW_PORTS`.

### 2. CI and docs

- **Sources:** `.github/workflows/lint.yml`, `cspell.json`, the testing parts of `CONTRIBUTING.md` and `CLAUDE.md`, `tests/run.sh`, `tests/Dockerfile`.
- **Do:** add a CI job running `./tests/run.sh --docker`; add the test files to the ShellCheck job; run `npx --yes cspell@10.5.2 --config cspell.json --no-progress .` and add words; replace the "no automated tests" statements, saying what the tests don't cover.

### 3. Stack teardown

- **Sources:** lib 1656–1759.
- **Cover:** `destroy_stack` on both runtimes: exactly which units, containers, files, networks, volumes and images it touches; declined confirmation changes nothing; idempotent; unrelated files in the quadlet dir survive.

### 4. Leftovers

- **Sources:** lib 1761–1958.
- **Cover:** `leftover_definitions`, `collect_leftovers`, `print_leftovers`, `remove_leftovers`, `remove_leftover_volumes` (never deletes unasked, `--keep`); config files current stacks use are kept.

### 5. Destroy and reset

- **Sources:** `scripts/destroy.sh`, `scripts/reset.sh`.
- **Cover:** declined or mistyped confirmation changes nothing; `--dry-run` changes nothing; `--yes` keeps settings, firewall rules and leftover volumes; `--leftovers`; `--full`; parked stacks on the inactive runtime; blocked during an unfinished switch. `destroy-stack.bats` already covers how both scripts handle a stack that can't be fully removed.

### 6. Backup and restore

- **Sources:** `scripts/backup.sh`, `scripts/restore.sh`; `backup_dest` in lib.
- **Cover:** destination resolution and errors, volumes backed up, missing volume skipped, retention (`MAX_BACKUPS`) removes only the oldest backups, restore options, services stopped and restarted, no overwrite without confirmation.

### 7. Settings files

- **Sources:** lib 1–20, 188–285, 1020–1044.
- **Cover:** `get_config_value`, `get_env_value`, `backup_dest`, `set_config_value`, `unset_config_value`, `get_state`, `set_state`, `unset_state`, `restore_settings_stash`, `_read_runtime_record`. Missing files and keys, quoted values, repeated keys, values containing `=`, spaces, `|` or `&` (the setters use `sed`), `~` expansion, stash never overwriting.

### 8. Image pins

- **Sources:** lib 398–484; `image_base`, `image_tag`, `detect_oci_version`, `record_upgrade` in `scripts/upgrade.sh`.
- **Cover:** `pinned_image`, `pin_default_of`, `set_image_pin` (replace, drop, atomic file), `pin_stack_images` idempotence, `swap_stack_image`, `replace_image_ref` (whole ref only: `postgres:17` must not touch `postgres:17.6`; dots are literal), `apply_image_pins` (empty and stale pin files, under `set -e`).

### 9. Server registry

- **Sources:** the "Server/deployment helpers" section of lib; `scripts/sync-servers.sh`.
- **Cover:** `parse_registry` (valid file, every rejection, nothing loaded after one), `load_config` (no settings, registry, older layout, registry winning, unreadable file), `write_registry` (serial, older layout converted, unknown stacks kept), `registry_set_server`/`registry_place_stack` refusing bad values, `receive_registry` (newer, joining, older, same, conflict, wrong server, invalid; nothing changed on refusal), `push_registry` with `ssh` stubbed, `sync-servers.sh --receive/--print`. The setup wizard and `migrate.sh` are tested on servers.

### 10. Managing servers

- **Sources:** `check_registry_current`, `registry_remove_server` and `server_probe` in lib; `scripts/servers.sh`; `sync-servers.sh --force`.
- **Cover:** the check against other servers' copies (same, older, newer, conflict, unreachable); removal with and without placed stacks; `servers.sh add` (answers, no answer, `--force`, already another server, newer list elsewhere, duplicate or bad values, single-server mode); `servers.sh remove` (placed stacks, `--unplace`, this server, unknown); `server_probe` without a runtime; `servers.sh status` (stray running stack, older list, no answer); `--force` settling a conflict and asking first. `ssh` is a stub answering for per-address folders.

## Notes for test writers

### Helpers

`sandbox_setup`, `stub`, `unstub`, `fake_runtime`, `fake_socket`, `write_conf`, `write_env`, `write_state`, `use_runtime`, `lib`, `fns`, `run_script` and `assert_*` are documented in [`helpers.bash`](helpers.bash). Move a fake there once two test files need it.

Tests that name every stack load a fixed set of stack files, so a new stack doesn't change them: `no_stack_files` (the nine built-in stacks only) or `fixture_stack_files` (plus the eleven planned stacks, frozen in `tests/fixtures/stacks/`). `stack-plugins.bats` writes its own fixture stack files.

`run.sh`'s container run works under bats 1.10, and every helper is in use. `image-pins.bats` shows `fns`: it pulls `upgrade.sh`'s pin helpers into a `lib` snippet.

For teardown tests, `helpers.bash` has `podman_host` and `docker_host` (deployed definitions for every stack), `deploy_quadlets`, `deploy_compose`, `compose_dir`, `snapshot` (checksums of everything under `HOME`) and `tree`. Compare the whole `$STUB_LOG` to show nothing else was called. `fake_world` is a runtime that holds containers, networks, volumes and images.

`reset.bats` runs whole scripts: `script <input> <name>` feeds stdin, and `fake_gum` answers gum's menu, confirmations (logged with their question) and text field. `destroy.sh` and `reset.sh` refuse a runtime that doesn't answer, so whole-script Docker tests use `rootless_docker_host` (or `fake_socket`): the rootful socket path can't be faked, and a rootful daemon always looks stopped.

In `leftovers.bats`, `quadlet` writes a quadlet the lab shipped (with its marker line) and `user_quadlet` one without. Only the first, or a removed stack's real contents, counts as a leftover, so a test of what removal spares needs a `quadlet` (or it passes with nothing collected).

`backup-restore.bats` has `volume_runtime`, which keeps each volume as a directory and runs the helper container's command on it for real, so a test can compare data. It refuses any path outside the test's directory (`/dev/null` aside); keep that guard if it moves to `helpers.bash`. It runs that command with the test image's GNU tools, not the helper image's BusyBox, and its `server docker` is rootless.

Test files that pass single-quoted code to `stub` or `lib` disable SC2016 at the top.

CI runs `./tests/run.sh --docker` and ShellChecks `tests/unit/*.bats`, so a new test file needs no workflow change. A new `.bash` file does: add it to the ShellCheck command in `lint.yml`, `CLAUDE.md` and `CONTRIBUTING.md` (`tests/*.sh` is already covered). Quadlet syntax isn't a unit test: CI runs `check-quadlets.sh` with Podman.

To read the library's arrays in a test, see `load_stacks` in `stack-data.bats` (`declare -p` from `lib`, re-declared with `-g`). The same file has a reader for the compose files.

### Testing without changing the code

- **Library functions:** `run lib '<snippet>'`. Write settings files first; the library reads them as it loads.
- **Script functions:** scripts have no source guard, so pull functions out with `fns`, or run the whole script with `run_script` and stubs.
- **PATH:** only the tools in `_SAFE_TOOLS` plus stubs. `sudo`, `ss`, `git`, `curl`, `dpkg`, `systemctl` and the runtimes don't exist until stubbed. A pass-through sudo is `stub sudo '"$@"'`. Without a `dpkg-query` stub no package counts as installed.
- **Prompts:** plain `ui_choose` and `ui_input` read `/dev/tty`. Redefine them in a `lib` snippet; for whole scripts, `stub gum '...'` and `unset AI_ENGINEERING_LAB_NO_GUM`. `ui_confirm` reads stdin, but without a terminal it prints no question, so a check on the question's text passes vacuously: redefine it to echo `$1`.
- **Hardcoded host paths** (`/var/run/docker.sock`, `/etc/...`, `/var/lib/...`) can't be faked. In the container there is no Docker socket and `/etc/os-release` says Ubuntu 24.04. Tests that depend on that should `skip` when the path exists (possible with `--local`), and untestable branches get listed here.
- Rootful Docker that needs sudo (`needs-sudo`) depends on the real socket, so only `runtime_query_problem` is tested for it, with `runtime_status` redefined; no whole-script run reaches it.
- `.gitignore` excludes `.env`, `*.tar.gz` and `*.bak`: create such fixtures in the test, don't commit them.

## Observations to check

Seen while reading the code, not yet proven by a test:

- `validate_env` sources `.env` (CLAUDE.md says scripts never do), so shell syntax in a value would run. No chunk covers it.
- The full Docker reset runs `docker system prune -a -f --volumes` and says every volume goes. Since Docker 23, `--volumes` prunes only anonymous volumes, so named ones the lab didn't create (and leftover volumes, which aren't asked about at that level) would stay. Needs a real Docker to confirm.
- `remove_leftovers` ignores a failed container or network removal and deletes the definition anyway, so `leftover_definitions` can't find it again. No chunk covers it.
- `backup.sh` archives volumes while their services run. PostgreSQL's documentation requires the server to be stopped for a file-level copy, so `ailab-postgres-data` archives may not be usable. Needs a real server to confirm.
- A single-stack backup counts towards `MAX_BACKUPS` like a full one, so repeated single-stack runs remove every backup that holds the other stacks.
- An unplugged backup drive leaves its mount point behind, so `backup.sh` would write to the local disk and report success. Needs a real mount to confirm.
- `restore.sh --from <dir>` doesn't check that the folder holds any archive: it warns per stack and still says "Restore complete". `--from` as the last argument exits with no message.
- `upgrade.sh` still moves every image but PostgreSQL across major versions. An application that migrates its data when that happens, so going back may not work. Needs a real server to confirm.
- A pin written by hand that moves PostgreSQL to another major version is applied; only a pin to `postgres:latest` is removed.
- After a `git pull` that changes a default tag, `upgrade.sh` run before `update.sh` finds no deployed file naming the new tag, so it records the pin but restarts the old version.
- `upgrade.sh`, `image_base` and `image_tag` split at the last `:`, so an untagged ref with a registry port, or a digest ref, is split wrongly. No stack uses either form.

## Bugs

Format: chunk, file and function, what happens, skipped test name.

None open.
