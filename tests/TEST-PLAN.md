# Unit test plan

One chunk per session. Status is `todo` or `done`; take the first `todo`.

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
| 8 | Image pins | `image-pins.bats` | todo |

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

## Notes for test writers

### Helpers

`sandbox_setup`, `stub`, `unstub`, `fake_runtime`, `fake_socket`, `write_conf`, `write_env`, `write_state`, `use_runtime`, `lib`, `fns`, `run_script` and `assert_*` are documented in [`helpers.bash`](helpers.bash). Move a fake there once two test files need it.

`run.sh`'s container run works under bats 1.10, and the stubs, fake runtimes and settings-file helpers are in use. Only `fns` has had nothing but a smoke test outside bats.

For teardown tests, `helpers.bash` has `podman_host` and `docker_host` (deployed definitions for every stack), `deploy_quadlets`, `deploy_compose`, `compose_dir`, `snapshot` (checksums of everything under `HOME`) and `tree`. Compare the whole `$STUB_LOG` to show nothing else was called. `fake_world` is a runtime that holds containers, networks, volumes and images.

`reset.bats` runs whole scripts: `script <input> <name>` feeds stdin, and `fake_gum` answers gum's menu, confirmations (logged with their question) and text field. `destroy.sh` and `reset.sh` refuse a runtime that doesn't answer, so whole-script Docker tests use `rootless_docker_host` (or `fake_socket`): the rootful socket path can't be faked, and a rootful daemon always looks stopped.

`backup-restore.bats` has `volume_runtime`, which keeps each volume as a directory and runs the helper container's command on it for real, so a test can compare data. It refuses any path outside the test's directory; keep that guard if it moves to `helpers.bash`.

Test files that pass single-quoted code to `stub` or `lib` disable SC2016 at the top.

CI runs `./tests/run.sh --docker` and ShellChecks `tests/unit/*.bats`, so a new test file needs no workflow change. A new `.bash` file does: add it to the ShellCheck command in `lint.yml`, `CLAUDE.md` and `CONTRIBUTING.md`.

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
- `backup.sh` archives volumes while their services run. PostgreSQL's documentation requires the server to be stopped for a file-level copy, so `postgresql-data` archives may not be usable. Needs a real server to confirm.
- An unplugged backup drive leaves its mount point behind, so `backup.sh` would write to the local disk and report success. Needs a real mount to confirm.
- `restore.sh --from <dir>` doesn't check that the folder holds any archive: it warns per stack and still says "Restore complete". `--from` as the last argument exits with no message.

## Bugs

Format: chunk, file and function, what happens, skipped test name.

The chunk 4 bugs are all in `scripts/lib-ai-engineering-lab.sh`, with their skipped tests in `leftovers.bats`:

- **Chunk 4**, `remove_leftover_volumes`: under `set -e`, a failed size lookup (`volume_size`, when the helper image isn't present) ends the script with no message before the first volume is asked about. Nothing is deleted. Skipped: "volumes are still asked about when the helper image is absent".
- **Chunk 4**, `leftover_definitions` (Podman): every quadlet no stack owns counts as a leftover, including ones the user wrote, and `remove_leftovers` stops and deletes them with their containers, networks and mounted config files. This follows the documented design ("no stack in `STACK_ORDER` owns"), but `reset.sh`'s header says what the project didn't create is kept. Skipped: "a quadlet the user wrote isn't a leftover".
- **Chunk 4**, `collect_leftovers`: config files that current stacks use are protected, but their volumes, containers and networks aren't. A volume a leftover container mounted is offered for deletion even if a stack uses it, and an old definition naming a current container or network gets it removed. Skipped: "a volume an installed stack uses isn't a leftover" and "an installed stack's container and network aren't leftovers".
- **Chunk 4**, `collect_leftovers` (Podman): a leftover quadlet that mounts `.env` or `.ai-engineering-lab.conf` from the quadlet dir puts it in `LEFTOVER_FILES`, and `remove_leftovers` deletes it. Skipped: ".env and the lab's config are never leftover files".

How `reset.sh` exposes two of these (chunk 5, skipped tests in `reset.bats`):

- User quadlets: they're listed as leftovers and removed after the typed `RESET`; `--yes` and `--leftovers --yes` remove them without asking. Skipped: "reset: a quadlet the user wrote survives".
- Missing helper image: `set -e` is in effect, so with any leftover volume the reset stops after removing the leftover definitions and before removing any stack, `--yes` included. Skipped: "reset: an absent helper image doesn't cut the reset short".

The chunk 6 bugs, with skipped tests in `backup-restore.bats`. **The first two lose data.**

- **Chunk 6**, `scripts/restore.sh`, `restore_volume`: the volume is emptied before its archive is read. With a damaged or truncated archive the data is destroyed, and the script reports it restored. Skipped: "restore: a damaged archive leaves the volume's data alone".
- **Chunk 6**, `scripts/backup.sh`: with the runtime unreachable every volume is skipped as "not found", the run reports "Backup complete", and the empty folder counts towards `MAX_BACKUPS`, so real backups are removed. Repeated runs remove them all. A run with no volumes does the same with a working runtime. Skipped: "backup: an unreachable runtime isn't reported as a complete backup" and "backup: an empty backup doesn't push out real ones".
- **Chunk 6**, `scripts/restore.sh`, `restore_stack`: `restore_volume … || true` turns `set -e` off inside it, so a failed volume creation or extraction still prints "restored" and the script succeeds. Skipped: "restore: a failed restore is reported as failed".
- **Chunk 6**, `scripts/backup.sh`: a failed run leaves its folder with partial archives. `restore.sh` offers it as a backup and retention counts it. Skipped: "backup: a failed run leaves nothing that looks like a backup".
- **Chunk 6**, `scripts/backup.sh`, `cleanup_old_backups`: every folder in the backup directory counts and the first by name is removed, whether or not the script made it. Skipped: "backup: folders that aren't backups are neither counted nor removed".
- **Chunk 6**, `scripts/backup.sh`: `MAX_BACKUPS=0` removes every backup, the new one included, and reports success. Skipped: "backup: MAX_BACKUPS=0 keeps the backup just made".
- **Chunk 6**, `scripts/restore.sh`: `--yes` is ignored when one stack is picked. Skipped: "restore: --yes skips the question for a single stack too".
- **Chunk 6**, `scripts/restore.sh`, `--help`: prints lines 2–9, the last being `set -euo pipefail`. Skipped: "restore: --help prints only the usage".

The chunk 7 bugs are all in `scripts/lib-ai-engineering-lab.sh`, with skipped tests in `settings.bats`. Which callers can reach them wasn't checked.

- **Chunk 7**, `set_config_value`, `set_state`: replacing a key puts the value into a `sed` replacement, so `&` becomes the old line (`a&b` is stored as `aK="old"b`), `|` breaks the command and `\` is interpreted. Skipped: "set_config_value stores &, | and backslashes when replacing" and the `set_state` twin.
- **Chunk 7**, `set_config_value`, `set_state`: a new key is appended to the last line when the file has no final newline, corrupting both; `RUNTIME` then reads as `podman"DOCKER_MODE="rootless`. Needs a hand-edited file. Skipped: "adding a key to a file without a final newline keeps the others" and "adding state to a file without a final newline keeps the others".
- **Chunk 7**, `get_env_value`: a quote at either end is stripped even when it isn't one of a pair, so `abc"` reads as `abc`. Skipped: "get_env_value keeps a quote that belongs to the value".
- **Chunk 7**, `restore_settings_stash`: a stashed file isn't restored over an existing one, but the stash is deleted anyway. If a new `.env` was created after an interrupted Podman removal, the original credentials are lost. Skipped: "a stashed file that differs from the present one isn't thrown away".
