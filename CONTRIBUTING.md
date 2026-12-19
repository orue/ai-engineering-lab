# Contributing

How to work on this project: where changes run, how to check them, the conventions the scripts follow, and the checklists for common changes. [README.md](README.md) is for people using the lab; [CLAUDE.md](CLAUDE.md) has the full architecture notes (the menu, the library, the runtime abstraction) this guide refers to.

## Contents

- [How changes reach a server](#how-changes-reach-a-server)
- [Tools](#tools)
- [Checks before you push](#checks-before-you-push)
- [Testing on a server](#testing-on-a-server)
- [Code conventions](#code-conventions)
- [Adding a stack](#adding-a-stack)
- [Changing an image version](#changing-an-image-version)
- [Changing the menu](#changing-the-menu)
- [Docs and the changelog](#docs-and-the-changelog)
- [Commits](#commits)
- [Pull requests and merging](#pull-requests-and-merging)
- [Versions](#versions)

## How changes reach a server

The repo is edited on one machine and runs on an Ubuntu server. Nothing you change takes effect until it's deployed:

1. Commit and push.
2. On the server, `git pull` in the clone.
3. Re-run what applies the change: `./scripts/install-<stack>.sh`, **Update containers → Update All** (`./scripts/update.sh`), or the script you changed. Pulling alone doesn't touch running services.

Deployed files (quadlets, compose files, config files, `.env`) live outside the repo, under `~/.config/containers/systemd/` and `~/.config/ai-engineering-lab/`, so a `git pull` never conflicts with them.

## Tools

| Tool | Why | Notes |
|---|---|---|
| bash 5 | The scripts use bash 4+ features | macOS ships bash 3.2, which can't run them. Use a container: `docker run --rm -v "$PWD:/w:ro" bash:5.2 bash -n /w/scripts/update.sh` |
| [ShellCheck](https://github.com/koalaman/shellcheck) 0.12.0 | Lint | The version CI uses. `.shellcheckrc` lets it follow `source` into `lib-ai-engineering-lab.sh` |
| [cspell](https://cspell.org/) | Spelling | `npx --yes cspell@10.5.2 …` needs no install |
| Docker with the compose plugin | Validates compose files, runs the unit tests | `docker compose config -q` needs no running daemon; the tests do |
| [bats](https://bats-core.readthedocs.io/) | Unit tests | Optional: on Linux with bats installed, `./tests/run.sh` uses it. Otherwise it runs them in a container it builds on the first run |
| An Ubuntu 24.04 server or VM | Real tests | Anything that installs packages, starts services or touches the firewall can only be tested there |

## Checks before you push

CI (`.github/workflows/lint.yml`) runs once per push to main and per PR update, in two parallel jobs, `Lint` and `Unit tests`. Draft PRs are skipped, a new push cancels the PR's older run, and `[skip ci]` in the commit message skips CI for that push. Run the checks first:

```bash
shellcheck ai-engineering-lab.sh scripts/*.sh scripts/stacks/*.sh tests/*.sh tests/helpers.bash tests/unit/*.bats
npx --yes cspell@10.5.2 --config cspell.json --no-progress .
for d in compose/*/; do (cd "$d" && docker compose config -q) || echo "FAIL $d"; done
./tests/run.sh
```

Add real words cspell doesn't know to `cspell.json`, or, in a stack's own files, to a `cspell:words` comment in that file. CI also checks every quadlet with Podman's generator (`./tests/check-quadlets.sh`), which needs Linux with Podman, so run it there if you have one. It uses the CI runner's Podman, and it doesn't catch a reference to a missing `.network` or `.volume` file (the unit tests do). On a server, check the deployed quadlets with `/usr/libexec/podman/quadlet --dryrun --user`.

## Testing on a server

The unit tests (`./tests/run.sh`; see [tests/TEST-PLAN.md](tests/TEST-PLAN.md)) use no real runtime and cover only part of the project. They can't show that a stack starts, a quadlet is valid or a restore works (CI's quadlet check covers syntax only), and the menu, install, update, setup, migration, runtime switch and uninstall have no tests planned. So try a change on a server before calling it done. Depending on what you changed:

- Install the affected stack on **both runtimes** (Podman, and Docker rootful or rootless), then **Health check** and **Service URLs**.
- **Update containers → Update All**, with some stacks installed and some not.
- **Remove a stack** with **Keep data**, reinstall, and check the data is still there.
- `./scripts/reset.sh --dry-run` to see that the new files are listed as the lab's.
- **Switch active runtime** if the change touches volumes, names or the runtime helpers.

When something fails, the useful output is `systemctl --user status <service>` and `journalctl --user -xeu <service>` (Podman) or `docker compose logs` in `~/.config/ai-engineering-lab/compose/<stack>/` (Docker).

## Code conventions

- **Strict mode:** every executable script starts with `set -euo pipefail`. `scripts/lib-ai-engineering-lab.sh` doesn't, because it's sourced and must not kill the shell that sources it.
- **Load the library plainly:** `source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"`. Don't add `2>/dev/null || true`; a missing library should stop the script.
- **Stack data lives in the library.** The `STACK_*` and `SERVICE_*` arrays in `lib-ai-engineering-lab.sh`, `lib-recommend.sh` and the stack files in `scripts/stacks/` are the single source of truth. Read them; don't copy them into a script.
- **Go through the runtime helpers.** Use `engine`, `service_state`, `service_ctl`, `stage_stack`, `start_stack`, `compose_cmd` and the rest instead of calling `podman`, `docker` or `systemctl` directly, so the code works on both runtimes.
- **Never guess the runtime.** The active runtime is `RUNTIME=` in `.ai-engineering-lab.conf` and nothing else. Only `switch-runtime.sh` changes it. Only `switch-runtime.sh`, `uninstall-runtime.sh`, `reset.sh` and `update-runtime.sh --runtime` act on the inactive runtime (through `act_as_runtime`).
- **Keep quadlets and compose files in sync:** ports, volumes, environment, health checks, image tags, and the same container, volume and network names.
- **Never read or write a volume's directory on disk.** It isn't accessible under rootful Docker. Use a helper container (`engine run --rm -v <volume>:/data "$HELPER_IMAGE" …`), as the backup, restore and seeding code does.
- **Never edit tracked files at runtime.** Server-specific state goes under `~/.config/ai-engineering-lab/` (see image pins in CLAUDE.md), so `git pull` keeps working.
- **Use `apt-get`, not `apt`.** `apt`'s progress bar resets the menu's pinned header.
- **gum lists need a height:** pass `--height "$(ui_max_height)"` to every new `gum choose` or `gum filter`, and use the `ui_*` wrappers so plain mode works without gum.
- **CSV values:** parse with `IFS=',' read -ra arr <<< "$var"`.
- **Ubuntu 24.04 and bash 5 only.** Don't add workarounds for macOS or other distros.

### Shell style

These are our conventions. Where they say nothing, the [Google Shell Style Guide](https://google.github.io/styleguide/shellguide.html) is the reference. Existing code changes only when you're editing it anyway; don't reformat files for style.

- **Layout:** 4 spaces, no tabs. Aim for 100 columns at most in new code; long strings and URLs may go over.
- **Functions:** `name() {`, without the `function` keyword, in lower_snake_case. Put `; then` and `; do` on the same line as the `if` or `for`.
- **Tests:** `[ ]` for ordinary tests, `[[ ]]` for pattern and regex matching, `(( ))` for arithmetic. Avoid a standalone `(( i++ ))`: under `set -e` it exits when the value is 0. Use `i=$((i + 1))`.
- **Quoting:** quote every expansion. Use braces only where needed (`${var}suffix`, `${arr[@]}`, `${var:-default}`).
- **Variables:** upper-case for globals and constants, lower-case `local` inside functions. Declare first, then assign from `$(...)` (`local x; x=$(cmd)`), because `local x=$(cmd)` hides the command's exit status. Don't use `readonly`: re-sourcing the library and test overrides would fail.
- **Errors:** errors and warnings go to stderr: `ui_error` and `ui_warning`, or `>&2`.
- **Pipelines:** don't write `cmd | grep -q …` under `pipefail`. `grep -q` exits at the first match, `cmd` gets SIGPIPE and the pipeline reports failure for a match. Capture the output first, then match it.
- **Comments:** every file starts with a comment (after the shebang) saying what it does. A new library function gets a comment in plain prose saying what it does, plus its arguments, output and return codes when they aren't obvious. No Globals/Arguments/Returns template.
- **`main`:** a new standalone script that defines functions ends with `main "$@"`. Existing scripts and sourced files don't need it. The `install-<stack>.sh` scripts are linear and exempt.
- **Avoid:** `eval` (unless every argument was escaped with `printf %q`), backticks, `let`, `expr` and aliases.


## Adding a stack

A stack that isn't one of the nine built-in ones is described by its own file, `scripts/stacks/<stack>.sh`, and lives in folders named after it. Adding one means writing only files with the stack's name in the path, so several stacks can be built at once without touching the same file. The library loads every stack file when it starts (see "Stack files" in `lib-ai-engineering-lab.sh`).

### Files a stack owns

- `scripts/stacks/<stack>.sh`
- `scripts/install-<stack>.sh`
- `quadlets/<stack>/`, `compose/<stack>/`, `configs/<stack>/`, `images/<stack>/`
- `docs/stacks/<stack>.md`, `docs/access/<stack>.md`
- `tests/unit/<stack>.bats`
- `changelog.d/<stack>.md`

Don't edit anything else in a stack's PR. If the stack needs a change to a shared file (the library, another stack, `.env.example`, the docs tables), list it in the PR under **Needs a shared change** and leave it for a separate PR.

### Steps

1. **`scripts/stacks/<stack>.sh`.** Set the stack's own keys, one per line, with the key quoted: `STACK_NAMES["<stack>"]="..."`. Start the file with `# shellcheck shell=bash` and `# shellcheck disable=SC2034`, and put words cspell doesn't know in a `# cspell:words ...` line.
   - `STACK_STATUS`: `planned` lists it in the catalog and dashboard as coming soon and nothing else knows it; `available` makes it installable. Available stacks go into `STACK_ORDER` before the dashboard, by `STACK_PHASE` and then by name.
   - **Catalog** (required; a test fails when one is missing): `STACK_NAMES`, `STACK_RAM_MB` (steady-state estimate), `STACK_PHASE` (`1-database` … `6-mlops`, or `platform`), `STACK_ROLE` (`data` | `ai` | `platform`), `STACK_SKILLS`, `STACK_CLOUD_EQUIV`, `STACK_DOCS_URL`, `STACK_SUMMARY` (one sentence). Where they apply: `STACK_DEPENDS`, `STACK_WEB_UI`, `STACK_BOOKS`, `STACK_S3_TESTED`, and `STACK_BUILD` with `STACK_BUILD_FILES` and `STACK_BASE_IMAGE` for an image built on the server.
   - **Requirements** (required; `lib-recommend.sh` reads them): `STACK_MIN_RAM_MB`, `STACK_MIN_CPU`, `STACK_DISK_GB`, `STACK_ARCH`, `STACK_GPU`, and `STACK_MIN_VRAM_GB` when a GPU is required. Check every image's architectures with `docker buildx imagetools inspect <image>` before setting `STACK_ARCH`.
   - **Once it's available:** `STACK_DESCRIPTIONS`, `STACK_SERVICES`, `STACK_QUADLETS`, `STACK_VOLUMES`, `STACK_IMAGES`, `STACK_SCRIPTS`, `STACK_CONFIG_FILES` if it copies config files, and for each service `SERVICE_INFO` (name, port, protocol) and, if it has a port, `SERVICE_UFW_PORTS`. `STACK_RUNTIMES` if it only works on one runtime. Check the ports against every `SERVICE_INFO` entry.
   - `CROSS_CALLS+=("<caller> <called> <port>")` for each stack it calls, or that calls it, across servers.
   - A `write_<stack>_env <dir>` function (a `-` in the name becomes `_`) if it writes a config file from this server's settings; it runs whenever the stack's config files are copied, on install and on update.
   - A `register_<stack>_in_litellm <file>` function if the stack serves a model through LiteLLM: it adds the model to the deployed `litellm-config.yaml`, and runs whenever the llm stack's config files are copied. See `scripts/stacks/vllm.sh`.
2. **`quadlets/<stack>/`:** `.container`, `.volume` and `.network` files, named like what they create (every container, volume and network is prefixed `ailab-`), with `EnvironmentFile=%h/.config/containers/systemd/.env`. Each starts with `# Managed by ai-engineering-lab: <file name>`; without it, the quadlet can't be cleaned up as a leftover if the stack is dropped.
   - A service other stacks call also gets `Network=ailab-net.network` (compose: `networks: [default, lab]` with the external `lab` network), and its callers use `lab_endpoint`.
   - Write published ports as `PublishPort=<host>:<container>` and `- "<host>:<container>"`, so the publish address can be added when they are deployed.
3. **`compose/<stack>/compose.yaml`:** the same containers, with matching `container_name`, volume `name:` and network names, and `.env` as an optional `env_file`.
4. **`configs/<stack>/`** for config files beyond environment variables. A `<name>.docker.<ext>` file replaces `<name>.<ext>` under Docker.
5. **`scripts/install-<stack>.sh`:** model it on `install-langfuse.sh` (prerequisites, secrets, `stage_stack`, config files or volume seeding, `start_stack`, URLs, `print_status_hint`). Pin every image to a tag (never `:latest`). Add settings with `ensure_env_value` / `ensure_env_secret`, so servers installed earlier get them too; a password the service stores on first start goes through `ensure_real_secret`. A database in the lab's PostgreSQL: `ensure_pg_database <name> <password .env key>`.
6. **Docs:** `docs/stacks/<stack>.md` and `docs/access/<stack>.md` (with `## macOS`, `## Windows`, `## Debian` and `## Fedora`); the dashboard shows both. The user-facing change goes in `changelog.d/<stack>.md`, and the `.env` settings it adds in the PR description.

`scripts/update.sh` needs nothing unless the stack needs more than pulling its images and restarting.

Afterwards, in a separate PR: the stack tables in `docs/STACKS.md` and `docs/SERVER-SCAN.md`, `.env.example`, folding `changelog.d/` into `CHANGELOG.md`, and an icon in `dashboard/src/components/StackName.tsx` if it has none.

## Changing an image version

Change the tag in the quadlet, the compose file and `STACK_IMAGES`. For JupyterLab or Pipelines, change the base image in `images/<stack>/Dockerfile` and `STACK_BASE_IMAGE`, run `images/<stack>/lock.sh` and bump the `localhost/ailab-jupyter` or `localhost/ailab-pipelines` tag everywhere. `update.sh` reads what to pull from the quadlets, so it needs no change. A server's older pin (`~/.config/ai-engineering-lab/image-pins`) then matches no default and is ignored. `grep -rn '<old tag>' .` finds anything left over.

## Changing the menu

Menu entries, their help text and destructive markers are in the `MENU` array in `ai-engineering-lab.sh`; `handle_action` maps each key to what it does, and `menu_entry_shown` hides entries that don't apply. When you add, rename or remove an entry, update the table in docs/MENU.md. Keep the menu opening straight away: show problems as header hints, not blocking checks.

## Docs and the changelog

- **README.md** is the short pitch: what the lab is, why, how to start and where to help. Everything longer goes in `docs/`; list each one in [docs/README.md](docs/README.md).
- **changelog.d/** holds one file per stack being added, `changelog.d/<stack>.md`, with its entry in the same style, so that stack PRs don't all edit CHANGELOG.md. They are folded into CHANGELOG.md, and deleted, after those PRs are merged.
- **CHANGELOG.md** follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/): add each user-visible change under **Unreleased**, in **Added**, **Changed**, **Fixed** or **Removed**, written for someone running the lab rather than for the code.

## Commits

- One logical change per commit, in the [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/) form used in the history: `type(scope): summary`, with types such as `feat`, `fix`, `refactor`, `docs` and `ci`, and a scope such as `menu`, `runtime`, `update` or a stack name.
- The body explains why, and what a user would notice.
- Never commit `.env`, `.ai-engineering-lab.conf` or anything else with credentials.

## Pull requests and merging

This project installs software and runs `sudo` on servers, so `main` is protected and nothing reaches it without a second person reading it.

- **No direct pushes to `main`.** Work on a branch (or a fork) and open a pull request. This applies to the maintainers too.
- **A maintainer must approve.** The maintainers are the code owners in [`.github/CODEOWNERS`](.github/CODEOWNERS). You can't approve your own PR, so each maintainer reviews the other's. New commits after an approval need a fresh one.
- **CI must pass** (the `Lint` and `Unit tests` jobs: ShellCheck, unit tests, example tests, dashboard build, quadlet check, spelling, compose check), and every review conversation must be resolved.
- **Merges are squashed**, and GitHub signs the resulting commit, so you don't need to sign yours. Only maintainers merge.
- **Only maintainers change the repository's settings and rules.** If a PR touches `.github/`, `scripts/`, `quadlets/`, `compose/` or `configs/`, expect a close read: those files run as root or decide what a server exposes.
- **Never put secrets, passwords, tokens, real hostnames or IP addresses in a PR**, in code, tests, docs, commit messages or screenshots. If one slips in, say so right away; it has to be rotated, because deleting it from the PR doesn't remove it from history.
- **Don't add a dependency, download or `curl | sh` without saying so** in the PR. New images are pinned to a tag, and new GitHub Actions to a commit.
- **Security problems go through private reporting**, not a PR or an issue. See [SECURITY.md](SECURITY.md).

## Versions

The version is in `VERSION` and shown by the menu and `./ai-engineering-lab.sh --version`. To release, move the **Unreleased** entries under a new `## <version> — <date>` heading in CHANGELOG.md and update `VERSION` in the same commit. While the project is at 0.x, minor versions may change behavior.
