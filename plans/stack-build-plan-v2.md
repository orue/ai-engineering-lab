# Building the planned stacks, without merge conflicts

<!-- cspell:words postgresdb -->

Eleven planned stacks, built in parallel sessions, arranged so that no two sessions ever edit the same file.

## Why the first plan conflicts

Adding a stack today means editing files every stack shares: about 20 arrays in `scripts/lib-ai-engineering-lab.sh`, the requirement arrays in `lib-recommend.sh`, `CROSS_CALLS` in `lib-placement.sh`, the `write_*_env` dispatch, tests that list every stack by name (`tests/unit/reset.bats`, `leftovers.bats`, `manage-servers.bats`), the docs tables, `cspell.json`, `.env.example` and `CHANGELOG.md`. Four sessions = four edits to the same lines.

## The fix: a stack is a set of files only it owns

Wave 0 changes the layout so that a new stack is described by **its own file**, `scripts/stacks/<stack>.sh`, plus its own folders. Shared files get edited by one session at a time only: Wave 0 before, and a short "wave close" after each wave.

| Who | Edits |
|---|---|
| Wave 0 (one session) | the library, tests, CONTRIBUTING, cspell, changelog layout |
| A stack session | only files with its stack's name in the path (list below) |
| Wave close (one session) | docs tables, `.env.example`, changelog, sample dashboard data |

Two stack sessions can't conflict, because they have no file in common. Stack PRs can merge in any order.

## Wave 0: make stacks pluggable

One session, one PR, merged and smoke-tested on the server before Wave 1 starts. **No behavior change** for the nine stacks that exist.

1. **Stack files.** The library sources every `scripts/stacks/*.sh` (directory overridable with `AI_ENGINEERING_LAB_STACKS_DIR`, for tests) after all arrays are declared, including those from `lib-recommend.sh` and `lib-placement.sh`, and **before** anything derived from `STACK_ORDER` is computed (`PLACEABLE_STACKS`, `pin_stack_images`, ...). A stack file sets its keys one by one (`STACK_NAMES[qdrant]="Qdrant"`, `SERVICE_INFO[ailab-qdrant.service]=...`, `STACK_MIN_RAM_MB[qdrant]=...`), appends to `CROSS_CALLS`, and may define `write_<stack>_env`.
2. **Status decides the list.** A stack file sets `STACK_STATUS[<stack>]=planned|available`. The loader adds `available` ones to `STACK_ORDER` and `planned` ones to `PLANNED_STACKS`. Plugged-in stacks go into `STACK_ORDER` before the platform stacks (dashboard, monitoring, monitoring-agent), ordered by `STACK_PHASE` and then by name, so no one edits an order list.
3. **Move the 11 planned stacks out** of the central arrays into `scripts/stacks/<stack>.sh`, each with `STACK_STATUS=planned` and the catalog and requirement values they have today. After this, making a stack real means editing only its own file.
4. **Generic env dispatch.** Replace the `case` that calls `write_langfuse_env` / `write_pipelines_env` with "call `write_<stack>_env` if it exists" (`-` becomes `_`).
5. **`ensure_pg_database <name> <password env key>`**: create or update the role, create the database if missing. Move `install-langfuse.sh` and `install-pipelines.sh` onto it. Five new stacks need it.
6. **Tests that list stacks.** Point the library at an empty stacks directory in `reset.bats`, `leftovers.bats` and `manage-servers.bats`, so their fixed lists stay true. Add `tests/unit/stack-plugins.bats`: a fixture stack file shows up in `STACK_ORDER` at the right position, in the catalog, in `PLACEABLE_STACKS`, and its `write_<stack>_env` runs; a planned one shows up only in the catalog; a stack file missing a required catalog array fails the existing catalog test.
7. **Spelling and changelog without a shared file.** New stack files put their words in an inline `cspell:words` comment at the top. Changelog entries go in `changelog.d/<stack>.md`; the wave close folds them into `CHANGELOG.md`. Say both in CONTRIBUTING.
8. **CONTRIBUTING "Adding a stack"**: rewrite it for the new layout, with the stack session's allowed-files list.
9. **Commit this plan** in `plans/`, so worktree sessions can read it.

Server check after merging: the menu opens, `./scripts/catalog.sh` lists the same 20 stacks with the same statuses, `./scripts/health.sh` is unchanged, the dashboard's catalog is the same.

The dashboard needs nothing: `StackName.tsx` already has icons for every planned stack that has one.

## What a stack session may edit

Only these, with `<stack>` being its own:

- `scripts/stacks/<stack>.sh` (already there after Wave 0)
- `scripts/install-<stack>.sh`
- `quadlets/<stack>/`, `compose/<stack>/`, `configs/<stack>/`, `images/<stack>/`
- `docs/stacks/<stack>.md`, `docs/access/<stack>.md`
- `tests/unit/<stack>.bats`
- `changelog.d/<stack>.md`

Plus **one named exception** per wave at most, given in its prompt (below). Anything else it thinks it needs: it stops, writes it in the PR description under "Needs a shared change", and carries on without it. The wave close or a follow-up handles it.

## Port reservations

Git can't catch two sessions picking the same port, so they are fixed here. Taken today: 3000, 3001, 3100, 3900, 4000, 5050, 5432, 8085, 8090, 8888, 9090, 9100, 9180.

| Stack | Host ports |
|---|---|
| qdrant | 6333 (HTTP), 6334 (gRPC) |
| metabase | 3002 |
| n8n | 5678 |
| open-webui | 8080 |
| mongodb | 27017 |
| mlflow | 5000 |
| forgejo | 3003 (HTTP), 2222 (SSH) |
| streaming | 9092 (Kafka), 8083 (Connect), 8086 (Kafka UI) |
| lakehouse | 8181 (Lakekeeper), 8082 (Trino), 8087 (Spark UI) |
| zenml | 8237 |
| vllm | none published |

## Waves

A wave's sessions run together. The only rule is that no two stacks in a wave share an exception file.

| Wave | Stacks | Exceptions (only this stack may edit it) |
|---|---|---|
| 0 | pluggable stacks + `ensure_pg_database` | everything, serially |
| 1 | qdrant, metabase, n8n, open-webui | none |
| 2 | mongodb, mlflow, forgejo, streaming | streaming: the postgres stack's files, for `wal_level=logical` |
| 3 | lakehouse, zenml, vllm | vllm: `configs/llm/`, `scripts/install-llm.sh` |

Each wave ends with a **wave close**. vllm needs an NVIDIA GPU server to test; leave it out of Wave 3 if there isn't one.

## Wave close

One session, after the wave's stack PRs are merged:

- move the wave's stacks from `docs/stacks/coming-soon.md` to the table in `docs/STACKS.md`, and add them to the table in `docs/SERVER-SCAN.md`
- add their settings to `.env.example` (each stack's PR lists them)
- fold `changelog.d/*.md` into `CHANGELOG.md` under Unreleased and delete the fragments
- refresh `dashboard/sample/*.json` if the samples should show them
- handle any "Needs a shared change" items from the wave's PRs

## How to run it

### Wave 0

1. In this session, say "do Wave 0". It's done on a branch, as one PR.
2. Review the PR. CI must be green.
3. Merge it (`gh pr merge <n> --squash --admin`, or however you merge your own PRs).
4. On the server: `cd ~/ai-engineering-lab && git pull`, then run the server check from the Wave 0 section. Nothing is reinstalled; this only proves nothing moved.

### A wave of stack sessions

1. **Start the sessions.** Either:
   - ask this session "start Wave 1": it starts one linked session per stack, each in its own worktree, with the prompt below; or
   - in the Claude app, start a new Code session in this repo with a worktree, and paste the stack's prompt. Repeat per stack.
2. **Let them work.** Each ends with a PR on branch `feat/<stack>` and says what it couldn't test. Answer their questions in their own sessions.
3. **Test each PR on the server, one at a time**, on both runtimes:
   ```bash
   cd ~/ai-engineering-lab && git fetch origin && git switch feat/<stack>
   ```
   ```bash
   ./scripts/install-<stack>.sh
   ```
   Then go through the checklist in the PR: health, open the UI, reboot or restart survives, backup and restore its volumes, destroy it. Switch runtime (`./scripts/switch-runtime.sh`) and repeat, or test the other runtime on a second server. Paste failures back into that stack's session; it fixes and pushes; `git pull` on the server and test again.
4. **Go back to main on the server** before testing the next branch:
   ```bash
   git switch main && git pull
   ```
   Destroy the stack first if you don't want to keep it.
5. **Merge** the tested PRs, in any order. No rebasing between them is needed, because they touch different files. If a PR does show a conflict, a session broke the allowed-files rule: send it back.
6. **Wave close**: tell this session "close Wave 1".
7. Start the next wave.

Run Wave 2 only after Wave 1 is closed. Waves could overlap, since stack files don't conflict across waves either, but then two wave closes edit the same tables at once.

## Session prompts

### Preamble (start of every prompt)

> Make the `<stack>` stack installable in ai-engineering-lab. Read `plans/stack-build-plan-v2.md` first and follow it: edit only the files listed under "What a stack session may edit" for `<stack>` (plus the exception named below, if any), use only the ports in its table, and follow CONTRIBUTING.md "Adding a stack". `scripts/stacks/<stack>.sh` already exists with `STACK_STATUS=planned`; set it to `available` and fill in every array the checklist names. Model the work on the langfuse and pipelines stacks (installer, quadlets, compose). Both runtimes: matching container, volume and network names; `docker compose config -q` and `tests/check-quadlets.sh`. Pin every image to a current tag checked at its source, and check its architectures before setting `STACK_ARCH`. Use `ensure_pg_database`, `ensure_env_secret`, `ensure_real_secret`, `lab_endpoint`. Put new words in a `cspell:words` comment in your own files, and the user-facing change in `changelog.d/<stack>.md`. Work on branch `feat/<stack>`, conventional commits with scope `<stack>`. Before the PR: shellcheck (`ai-engineering-lab.sh scripts/*.sh scripts/stacks/*.sh tests/*.sh tests/helpers.bash tests/unit/*.bats`), `cspell --config cspell.json .`, `./tests/run.sh`. The PR lists the `.env` settings it adds, anything under "Needs a shared change", and a server test checklist for Podman and Docker: install, health, UI, restart, backup and restore of its volumes, destroy. Don't merge. You can't reach the server; say plainly what's untested. Docs are short and plain, like the existing `docs/stacks/*.md`; the access guide has `## macOS`, `## Windows`, `## Debian` and `## Fedora` sections and uses `<server>` for the address.

### Wave 1

**qdrant**
> [preamble, stack = qdrant] One container, `ailab-qdrant`, image `qdrant/qdrant`, pinned. Ports 6333 and 6334. Volume `ailab-qdrant-data`. API key via `ensure_env_secret QDRANT_API_KEY`, passed as `QDRANT__SERVICE__API_KEY`. Join `ailab-net`; `CROSS_CALLS` `jupyter qdrant 6333` and `pipelines qdrant 6333`. No dependencies. Docs: a short Python example from JupyterLab using the key. Access guide: the web UI at `http://<server>:6333/dashboard`.

**metabase**
> [preamble, stack = metabase] One container, `ailab-metabase`, host port 3002 (3000 inside). App database in PostgreSQL via `ensure_pg_database metabase METABASE_DB_PASSWORD`, with `MB_DB_TYPE=postgres` and the `MB_DB_*` settings. Join `ailab-net`; `CROSS_CALLS` `metabase postgres 5432`. Docs: add the lab's PostgreSQL as a data source, suggest a read-only role. The admin account is made in the browser on first visit; say so.

**n8n**
> [preamble, stack = n8n] One container, `ailab-n8n`, port 5678, volume `ailab-n8n-data` for `/home/node/.n8n`. PostgreSQL via `ensure_pg_database n8n N8N_DB_PASSWORD` (`DB_TYPE=postgresdb`, `DB_POSTGRESDB_*`). `N8N_ENCRYPTION_KEY` via `ensure_env_secret`; the docs warn that losing it makes stored credentials unreadable and that it's in `.env`, so `BACKUP_STATE` must stay on. `N8N_SECURE_COOKIE=false` only if the lab serves plain HTTP on the LAN, with a comment saying why. Join `ailab-net`; `CROSS_CALLS` `n8n postgres 5432` and `n8n llm 4000`.

**open-webui**
> [preamble, stack = open-webui] One container, `ailab-open-webui`, port 8080, volume `ailab-open-webui-data`. It uses the LiteLLM gateway, not Ollama: `OPENAI_API_BASE_URL` from `lab_endpoint llm ailab-litellm 4000 4000`, with a LiteLLM key obtained the way other stacks get one (reuse it; if that needs a change to the llm stack, write it under "Needs a shared change" instead). `ENABLE_OLLAMA_API=false`. `WEBUI_SECRET_KEY` via `ensure_env_secret`. `STACK_DEPENDS` `llm`; `CROSS_CALLS` `open-webui llm 4000`. Docs: the first account made becomes the admin.

### Wave 2

**mongodb**
> [preamble, stack = mongodb] One container, `ailab-mongodb`, port 27017, volume `ailab-mongodb-data`. Root user and password via `ensure_env_secret` (`MONGO_INITDB_ROOT_USERNAME`, `MONGO_INITDB_ROOT_PASSWORD`), applied with `ensure_real_secret`, since MongoDB stores them on first start. Health check: `mongosh --quiet --eval 'db.runCommand({ping:1}).ok'`. Join `ailab-net`. No web UI container: the GUI is **MongoDB Compass**, installed on the user's own computer, plus `mongosh`. Backups: the volume tarball, with the same note about consistency the PostgreSQL docs give.
>
> `docs/access/mongodb.md` explains how to install Compass as a desktop app, put it where they'll find it, and connect. Check every command, package name and download URL at mongodb.com before writing it; don't write a version number into the guide. Start with the connection string, used on every system: `mongodb://<user>:<password>@<server>:27017/?authSource=admin`, and where to find the user and password (`.env` on the server).
> - `## macOS`: `brew install --cask mongodb-compass`, or the `.dmg` from the Compass download page dragged into Applications. To keep it handy: open it, then right-click its Dock icon → Options → Keep in Dock. First launch may need right-click → Open if macOS blocks it. Name both the Apple silicon and Intel downloads.
> - `## Windows`: `winget install` with the Compass package id (check the current id with `winget search MongoDB.Compass`), or the `.exe`/`.msi` installer. The installer adds a Start menu entry; to get a desktop shortcut, right-click it in Start → Open file location → right-click → Send to → Desktop. Pinning to the taskbar works the same way.
> - `## Debian` (Debian and Ubuntu): download the `.deb` and `sudo apt install ./mongodb-compass_<version>_amd64.deb`. It shows up in the app menu; to add it to favorites in GNOME, right-click it in the app grid → Pin to Dash. For a desktop icon: `cp /usr/share/applications/mongodb-compass.desktop ~/Desktop/` then right-click it → Allow Launching (check the `.desktop` file name the package installs).
> - `## Fedora`: download the `.rpm` and `sudo dnf install ./mongodb-compass-<version>.x86_64.rpm`; then the same app menu and desktop steps as Debian.
> - Say which CPUs the Linux packages exist for; if there's no ARM build, say so and point to `mongosh`.
> - End with the first connection: New connection → paste the string → Save & Connect, and naming it "AI-LAB".

**mlflow**
> [preamble, stack = mlflow] `ailab-mlflow`, port 5000. Backend store in PostgreSQL via `ensure_pg_database mlflow MLFLOW_DB_PASSWORD`; artifacts in the existing `mlflow` bucket in Garage, with the S3 key handled the way langfuse does it (`lib-s3.sh`). The official image lacks `psycopg2` and `boto3`: build a small image under `images/mlflow/` with the `STACK_BUILD` pattern, or use an image that has them; explain the choice in the PR. `STACK_DEPENDS` `postgres,object-storage`. `CROSS_CALLS` for postgres and object-storage, plus `jupyter mlflow 5000` and `pipelines mlflow 5000`. Docs: log a run from JupyterLab.

**forgejo**
> [preamble, stack = forgejo] The server, `ailab-forgejo` (ports 3003 HTTP and 2222 SSH, volume `ailab-forgejo-data`, PostgreSQL via `ensure_pg_database forgejo FORGEJO_DB_PASSWORD`), and a runner, `ailab-forgejo-runner`. The runner needs a container engine for jobs: that's the hard part. Before writing the runner, put a design in the PR description that works on rootless Podman and on rootful and rootless Docker without giving jobs root on the host, and ask in this session before going beyond the user's own socket. The installer registers the runner itself through the Forgejo CLI. `STACK_DEPENDS` `postgres`. 2222 goes in `SERVICE_UFW_PORTS`.

**streaming**
> [preamble, stack = streaming] **Exception:** you may also edit `quadlets/postgres/`, `compose/postgres/`, `configs/postgres/` and `scripts/install-postgres.sh` (not the central library) for one change: `wal_level=logical`, applied so older servers get it on update, with the restart it needs called out. No other session touches these in Wave 2. Kafka 4 in KRaft mode (`ailab-kafka`, 9092), Kafka Connect with the Debezium PostgreSQL connector (`ailab-kafka-connect`, 8083), Kafka UI (`ailab-kafka-ui`, 8086). Own network `ailab-streaming`; Kafka also on `ailab-net`. A replication role for Debezium. Advertised listeners must work from other containers and from the LAN, on both runtimes. `STACK_DEPENDS` `postgres`.

### Wave 3

**lakehouse**
> [preamble, stack = lakehouse] Iceberg with Lakekeeper (REST catalog, 8181, PostgreSQL via `ensure_pg_database lakekeeper LAKEKEEPER_DB_PASSWORD`), Trino (8082) and Spark (8087 UI), storing data in the existing `lakehouse` bucket. First write a design in the PR: containers, memory limits that fit `STACK_RAM_MB` 16000, how Trino and Spark get the S3 key and the catalog. Build Lakekeeper + Trino first and Spark in later commits, so the PR is usable without Spark. Docs: a PyIceberg or Spark example from JupyterLab. `STACK_DEPENDS` `postgres,object-storage`.

**zenml**
> [preamble, stack = zenml] First check which databases the current ZenML server release supports. PostgreSQL: use `ensure_pg_database`. Only MySQL or SQLite: use SQLite on a volume, drop postgres from `STACK_DEPENDS`, and say why in the PR. `ailab-zenml`, port 8237. Artifact store in Garage: create a `zenml` bucket from your own installer with the `lib-s3.sh` helpers; if that needs a change to the object-storage stack, put it under "Needs a shared change". Docs: connect from JupyterLab with `zenml login`.

**vllm** (needs a GPU server)
> [preamble, stack = vllm] **Exception:** you may also edit `configs/llm/` and `scripts/install-llm.sh`, to register vLLM's model in LiteLLM the way Ollama models are registered. `ailab-vllm` on an NVIDIA GPU, no published port; LiteLLM reaches it over `ailab-net`. Use `gpu_present`, `gpu_ready`, `gpu_apply`, and `STACK_GPU` so the recommender refuses it without a GPU. The model is chosen at install, defaulting to one that fits the VRAM in the server profile. `STACK_DEPENDS` `llm`. If you can't test on a GPU server, say so at the top of the PR.
