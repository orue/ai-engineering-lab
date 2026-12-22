# Changelog

Notable changes to this project. The version is in `VERSION`.

## Unreleased

The entries under **Breaking** are the latest and override older ones below them.

### Reset, migrate, backups and messages

- **Breaking:** `reset.sh --full` now also deletes named volumes (`docker volume prune -a`). Since Docker 23, `docker system prune --volumes` removes only anonymous volumes, so named volumes survived a full reset. Back up anything you want to keep before a full reset. The `--yes` help, the confirmation and the leftover-volumes list say that `--full` also deletes the volumes of removed stacks, without asking about each one.
- `uninstall-runtime.sh` names the stacks still deployed when Docker is no longer installed (for example, replaced by `podman-docker`), instead of saying no stacks depend on Docker.
- `migrate.sh`: a failed volume transfer now says the stack is stopped on this server with its data intact, how to start it again, and to remove the partial copy on the destination before retrying. A failed check on the destination shows the destination's whole output.
- Scheduled backups under rootful Docker stop at once with a stated reason when Docker needs a sudo password. A fix is to add the user to the `docker` group or allow passwordless `sudo` for `docker`.
- The Docker identity check says the answer "doesn't confirm it is Docker". Under rootless Docker, Docker's own `rootless` context is no longer reported as a setting being ignored.
- A failed prune no longer stops `reset.sh --full` partway through. It warns and goes on to the firewall and settings steps. After a failed prune, `reset.sh --full` ends with "Uninstall / reset complete, but the full wipe left some Docker data" instead of a plain "complete".
- `migrate.sh`'s hint to remove a half-copied volume on the other server mentions `sudo docker`, for when your user isn't in the `docker` group there. The other server's output in the error is indented.
- `reset.sh --leftovers` refuses `--full` and the settings and firewall options (`--wipe-settings`, `--keep-settings`, `--remove-firewall`, `--keep-firewall`) instead of ignoring them. With `--full` it said each volume would be asked about, then neither asked about nor deleted any. `--yes` and `--dry-run` still work with `--leftovers`.

### Breaking: Podman is removed, Docker only

- Docker Compose, rootful or rootless, is the only container runtime. Podman, Quadlets and `quadlets/` are gone, and so are `setup-podman.sh`, `switch-runtime.sh`, `runtime-status.sh`, `tests/check-quadlets.sh` and every `--runtime` option. There is no active and inactive runtime any more: nothing is switched, parked, put to sleep or woken.
- The menu's Container runtime section is now **Set up Docker** (before a runtime is recorded, or when Docker is missing), **Check / repair runtime**, **Update runtime packages** and **Remove runtime**. The header shows only Docker. **Install Podman**, **Switch active runtime**, **Roll back unfinished switch**, **Make the other runtime active** and **Runtime status** are gone.
- `STACK_QUADLETS` and `STACK_RUNTIMES` are no longer catalog fields: remove them from stack files in `scripts/stacks/`. New `STACK_NETWORKS` lists the networks a stack owns, so destroy, reset and the leftovers scan find them.
- Images are no longer updated automatically (`podman auto-update` is gone, and docs/AUTO-UPDATE.md with it). Run `./scripts/update.sh` to pull the pinned versions and `./scripts/upgrade.sh` for the newest.
- After a reboot Docker restarts the containers by their restart policy; there is no ordering between stacks.
- Safety: `reset.sh` and `uninstall-runtime.sh` refuse to remove or prune when the docker command talks to Podman (a leftover `DOCKER_HOST` or a socket that links to Podman's), and `migrate.sh` refuses a destination that doesn't run Docker or whose Docker doesn't answer, before stopping anything.
- Safety: the scripts that delete (`reset.sh`, `uninstall-runtime.sh`, `destroy.sh`, `start-fresh.sh`, `restore.sh`, `migrate.sh`, the menu's "Remove a stack"), `backup.sh` and `servers.sh --probe` use this server's own Docker and ignore a foreign `DOCKER_HOST`, docker context or `DOCKER_TLS*` setting (`ssh://`, `tcp://`, `docker context use`), saying so. They also refuse an answer that isn't confirmed to come from Docker (an `Engine` component; not Podman, not a failing `docker version`), `uninstall-runtime.sh` only acts when Docker itself is installed, and `migrate.sh` refuses a destination whose repo is too old to check this.
- `.env` and `.ai-engineering-lab.conf` stay in `~/.config/containers/systemd/` on existing servers, despite the name.
- **A server that runs Podman:** a conf with `RUNTIME=podman` is refused ("Podman is no longer supported") and the scripts that act on stacks or Docker, or upgrade the OS, stop. Move it to Docker with the old scripts at commit `eb1a132` (back up first; untested on a server), then pull this version and run `./scripts/update.sh`. A server that already runs Docker needs nothing. The steps are in [docs/CONTAINER-RUNTIME.md](docs/CONTAINER-RUNTIME.md#servers-that-ran-podman).

### Breaking: no tiers, no recommendations

- Tier 1, Tier 2 and Optional are gone, and so is **Tier 1 lite**. No stack is recommended or pre-selected in any mode: **Install a stack** and **Install all stacks** list every stack as **Fits on this server**, **Over capacity** or **Not supported here**, judged one by one against the RAM, CPU and disk this server has left, and warn before an install that would exceed it.
- **Start fresh** (was **Start fresh with Tier 1**) reinstalls the stacks that were installed. **Remove leftovers** no longer offers to install Tier 1. The first-run hint says to choose **Install a stack**.
- The placement proposal fills servers in menu order and has no smaller form of a stack.
- The LLM gateway still defaults to a smaller model (`qwen3:1.7b`) when the RAM budget can't hold the database and the model together.
- Dashboard: `schema` is now `2` (the `tier` and `tiers` fields are gone from `catalog.json`). Update every server before the dashboard shows a server that still reports `1`. The dashboard no longer suggests a next stack or a server for it, and has no tier filter or column.
- `STACK_TIER` is no longer a catalog field: remove it from stack files in `scripts/stacks/`.

### Warnings and errors go to stderr

- The `!` warnings and `✗` errors the scripts print now go to stderr, so `./scripts/x.sh > out.txt` shows them on the terminal instead of burying them in the file, and `2>` can capture them alone. They have no color when stderr isn't a terminal.

### Fixed

- The menu's `.env` check reads the values without running the file (`validate_env` used to `source` it, so shell syntax in a value would run).
- Some checks in the shared library (GPU runtime for Docker, installed packages, the service-to-stack lookup, user lingering, the podman-docker shim) could report a miss although the text matched, when the command they read from was still writing as the match was found. They now read the output first.

### The server list follows installs and removals

- **Install a stack** in multi-server mode updates the server list: a stack not on it is added for this server, and one the list has on a server where it isn't installed is moved here after asking. If the other server has it installed, Cancel is the default, or a separate copy can be installed with the list left alone; if it doesn't answer, the install goes on with the list unchanged. The list changes only after the installer succeeds, and an outdated list cancels the install first.
- **Remove a stack → Delete everything** and `destroy.sh` take a fully removed stack off the list when it is placed on this server. **Keep data** leaves it.
- New `./scripts/servers.sh fix [--yes]` and the menu entry **Correct the server list** update the list to what the servers really run. `servers.sh status` and the Servers section point to them.
- The installers still never change the list; their note now points to `servers.sh fix`.

### Servers section and a RAM and disk panel

- In multi-server mode the main menu shows **Servers** instead of **Services**: one block per server with its address, how many stacks run, the planned RAM, and each installed stack with its state. Other servers are asked over SSH and cached for 90 seconds; one that doesn't answer says why. Single-server mode is unchanged.
- **Install a stack** and **Install all stacks** open with a panel of this server's RAM and disk as bars: installed stacks, free for new stacks, and what is held back or kept free, plus what the lab uses right now.
- **Can't run on this server** lists each unsupported stack with its own reason, and says what the server has: `this server has none` or `this server's GPU has 6 GB`.

### The install menu stops recommending in multi-server mode

- **Install a stack** lists every stack with a capacity label (**Fits**, **Over capacity**, **Installed**) judged against this server's RAM, plus an **installed on <server>** column when another server already has the stack installed (asked over SSH when the menu opens; nothing is shown otherwise, and the server list's placement is no longer shown). Nothing is recommended and no server is suggested.
- **Install all stacks** in multi-server mode shows the same capacity view as **Install a stack**: this server's RAM budget, what can't run here, how many stacks belong to other servers, and Fits / Over capacity / Installed labels.
- The server list at the top of the menu is one block per server: name and address in columns, a stack count (or "no stacks placed"), and the stack names wrapped on stack boundaries.
- Installing a stack that would exceed this server's capacity warns first and asks to continue.
- Placement still shows **RAM planned per server**; a server's own scan is used, and a missing one is fetched over SSH.

### Stacks are spread over the servers

- The proposed placement now balances the servers by the share of their RAM budget still free, instead of keeping each role on one server, which put almost everything on the largest one. **Spread the stacks that aren't installed yet** re-proposes a layout already saved (installed stacks stay). The install menu names the server a stack belongs to (**On beta**) instead of **Elsewhere**.

### Multi-server setup puts the SSH keys in place

- **Join**, **Create the server list**, **Place stacks** and **Add a server** now check key login between servers in both directions and offer to set it up. You type the other account's password once. It asks before letting another server log in here. See [SSH keys](docs/MULTI-SERVER.md#ssh-keys).

### vLLM needs an NVIDIA GPU; keep it out of backups

- **vLLM needs an NVIDIA GPU with 8 GB of memory or more**, with the NVIDIA Container Toolkit set up for your runtime. Without one, the menu lists it as not supported here and its installer stops before changing anything.
- Its only volume holds the model weights: several GB that it can download again. An empty `BACKUP_STACKS` backs up every stack, vLLM included, so on a server with vLLM list the stacks you want there and leave `vllm` out.

### PostgreSQL restarts once on Update All

- **PostgreSQL now runs with `wal_level=logical`**, which Streaming's Debezium needs. Changing it takes a restart, so the next **Update All** restarts PostgreSQL once **on every server that runs it**, whether or not you install Streaming. Apps using PostgreSQL lose their connections for a few seconds. Re-running `./scripts/install-postgres.sh` does the same; **Sync only** doesn't.
- With Streaming installed, a replication slot may hold back at most 10 GB of WAL (`POSTGRES_MAX_SLOT_WAL_KEEP_SIZE` in `.env`). Past that, PostgreSQL invalidates the slot and the connector has to start over. Its installer sets this without a restart.

### Eleven new stacks

All optional. Install them with **Install a stack** or their `./scripts/install-<stack>.sh`. None has been run on a real server yet.

- **MongoDB**, a document database, on port 27017. No web UI: browse it with MongoDB Compass or `mongosh` from your own computer; the [access guide](docs/access/mongodb.md) shows how to install Compass on macOS, Windows, Debian and Fedora. The installer adds `MONGO_INITDB_ROOT_USERNAME` (`admin`) and a generated `MONGO_INITDB_ROOT_PASSWORD` to `.env`, and warns when the CPU is too old for MongoDB (no AVX, or a Raspberry Pi 4). **Upgrade images** never changes its version; [docs/stacks/mongodb.md](docs/stacks/mongodb.md) says how to upgrade by hand.
- **Streaming** (Kafka + Debezium): Kafka 4 on port 9092, Kafka Connect with the Debezium connectors on 8083, and Kafka UI on 8086 (user `admin`, `KAFKA_UI_PASSWORD` in `.env`). It adds a `debezium` role to PostgreSQL for change data capture. A connector you stop or delete keeps its replication slot, and removing the stack doesn't drop slots: drop them yourself ([docs/stacks/streaming.md](docs/stacks/streaming.md)). Set `KAFKA_ADVERTISED_HOST` when clients reach the server by another address.
- **MLflow** (port 5000): experiment tracking and a model registry. Runs and models go in a new `mlflow` database in PostgreSQL, logged files in the `mlflow` bucket in object storage. The image is built on the server (the official one plus the PostgreSQL driver and boto3). No login. Adds `MLFLOW_DB_PASSWORD` to `.env`; `MLFLOW_ALLOWED_HOSTS` adds host names it answers to. See [docs/stacks/mlflow.md](docs/stacks/mlflow.md).
- **Forgejo**: a Git server on port 3003 (SSH on 2222) with its data in PostgreSQL, and an Actions runner the installer registers itself. The installer makes the admin account (`FORGEJO_ADMIN_USER`, `FORGEJO_ADMIN_PASSWORD` in `.env`) and turns sign-up off. The runner uses the lab user's own Podman or rootless Docker socket and never hands it to jobs; under rootful Docker there is no runner, because it would give CI jobs root. **Actions need Podman or rootless Docker**; the Git server works on any runtime.
- **Metabase** (port 3002): charts and dashboards over your data. It keeps its own data in a `metabase` database in PostgreSQL. Make the admin account in the browser on the first visit.
- **n8n** (port 5678): workflow automation. It keeps its workflows and credentials in a new `n8n` database in PostgreSQL. You make the owner account on your first visit. Its encryption key is `N8N_ENCRYPTION_KEY` in `.env`: lose it and the saved credentials can't be read, so keep `BACKUP_STATE` on.
- **Open WebUI** (port 8080): a chat page for the models behind the LLM gateway. It talks to LiteLLM only, with its master key; the first account made becomes the admin. Adds `WEBUI_SECRET_KEY` to `.env`.
- **Lakehouse**: Iceberg tables in the `lakehouse` bucket, with Lakekeeper as the catalog (port 8181, its own `lakekeeper` database in PostgreSQL), Trino for SQL (8082) and a Spark Connect server (UI on 8087; Connect itself only from containers on the server). It needs about 16 GB of RAM. The installer creates the `lakehouse` warehouse and downloads Spark's Iceberg jars, checking their checksums. No login on any of them. Adds `LAKEKEEPER_DB_PASSWORD` and `LAKEKEEPER_ENCRYPTION_KEY` to `.env`. See [docs/stacks/lakehouse.md](docs/stacks/lakehouse.md).
- **vLLM** serves one model on an NVIDIA GPU, behind the LLM gateway as the model `vllm`; it publishes no port. The installer suggests a model sized to the GPU's memory and saves it as `VLLM_MODEL` in `.env`. Other settings: `VLLM_MAX_MODEL_LEN`, `VLLM_GPU_MEMORY_UTILIZATION`, `VLLM_EXTRA_ARGS`, `HF_TOKEN`. See [docs/stacks/vllm.md](docs/stacks/vllm.md).
- **ZenML** (port 8237): a server for ML pipelines, their runs and artifacts. It keeps its data in SQLite on its own volume (ZenML's server supports only MySQL and SQLite, not PostgreSQL); artifacts go in a new `zenml` bucket in object storage. **x86_64 only.** Adds `S3_BUCKET_ZENML`, `ZENML_ADMIN_USER`, `ZENML_ADMIN_PASSWORD`, `ZENML_SECRETS_KEY` and `ZENML_JWT_SECRET` to `.env`. See [docs/stacks/zenml.md](docs/stacks/zenml.md).
- **Qdrant**, a vector database. Web UI at `http://<server>:6333/dashboard`, REST on 6333, gRPC on 6334; its firewall rule opens both. The installer makes `QDRANT_API_KEY` in `.env`; JupyterLab and Pipelines on other servers can reach it on 6333. See [docs/stacks/qdrant.md](docs/stacks/qdrant.md).

### Docs in the dashboard

- The SQL phase is now **Database** (`1-database`), and the Dashboard stack is in its own **Platform** group, outside the learning path.
- The logo links back to the overview, which no longer says that everything is running when it is.
- The overview shows the mode: single-server or multi-server. A stack's two guides are now called **How to use it** and **How to connect**.
- Each stack shows its product's icon next to its name.
- The header shows the full AI-LAB logo, Docs comes before Learning path, and links to official documentation open in a new tab.
- A **Docs** tab: for each stack, how to use it in the lab, how to reach it from **macOS, Windows, Debian or Fedora** ([docs/access](docs/access/README.md)), and a link to the official documentation. Run **Update containers** to get it. The Windows, Debian and Fedora commands haven't been tried on a real machine.

### New dashboard

- **Rebuilt in React**, with three views: an overview with every server's RAM drawn to scale, a catalog of which stack is where, and the learning path. Light and dark.
- **On an existing server** run `git pull`, then `./scripts/install-dashboard.sh` (don't let Update do that pull: the running script still copies the old page). The image is now built on the server, so it needs Docker Hub and the npm registry once.
- **All servers on one page.** The others send their status to the dashboard's server over SSH every minute. Nothing new is opened to the network.
- A systemd user timer keeps the status fresh (`scripts/status-timer.sh`).
- The dashboard volume now has `servers.json`. `status.json` and `catalog.json` carry a `schema` number, and `status.json` adds the release and the last backup. See `docs/stacks/dashboard.md`.

### Documented and fixed

- **New guides** in `docs/guides/` and `docs/stacks/`: getting started, a learning path, accessing and operating the lab, troubleshooting, what's verified, known limits for production, and a guide for each of the nine stacks.
- The guides now say who they're for, what each stack teaches and what a healthy service looks like, and explain more terms.
- The README said eight stacks were installable and 12 planned. It's nine and 11.
- Two entries further down are out of date. Langfuse and Pipelines are installable, the shared network is `ailab-net` (not `ai-engineering-lab`), and Tier 1 lite uses `qwen3:1.7b`, not a 1B model.
- The README now covers supported environments, the RAM each form of Tier 1 needs, recommendation groups, security defaults and cloud providers.
- `scan-server.sh` quoted too high a figure for Tier 1 lite; it now uses the same estimates as the recommendations.

### Breaking

- **pgAdmin replaces CloudBeaver** (port 5050 instead of 8978, volume `ailab-pgadmin-data`). On an existing server run `git pull`, then `./scripts/install-postgres.sh` (don't let Update do that pull: the running script still lists the removed files and stops). The installer removes CloudBeaver, adds `PGADMIN_DEFAULT_EMAIL` and `PGADMIN_DEFAULT_PASSWORD` to `.env` and registers the database. PostgreSQL data is untouched. CloudBeaver's volume `ailab-cloudbeaver-data` and any firewall rule for 8978 stay until you remove them. Saved CloudBeaver queries and connections are not moved over.
- **Containers, volumes and networks are prefixed `ailab-`,** the `postgresql` stack is now `postgres` and the shared network is `ailab-net`. **Data is not copied into the new volumes.** On an existing server run `./scripts/reset.sh --leftovers` first (it offers a backup of the old volumes and asks about each one), then install Tier 1 and load what you want to keep. The installers stop while an old deployment is there. Registry entries and `BACKUP_STACKS` naming `postgresql` still work.
- **Removed the Caddy Proxy stack and the old Monitoring stack,** `docs/HTTPS-SETUP.md` and the `PROXY_DOMAIN` setting. There is no TLS proxy for now. Monitoring comes back as a new stack (see Added). `reset.sh --leftovers` removes what the old ones left.
- **The catalog has 20 stacks,** nine available and 11 planned (shown as coming soon, not selectable), with new learning phases (`1-sql`, `2-pipelines`, `3-lakehouse`, `4-streaming`, `5-ai`, `6-mlops`) and `status`, GPU, web UI, book and build fields.
- **Default models** are now `qwen3:4b-instruct-2507-q4_K_M` (CPU), `qwen3:1.7b` (lite) and `qwen3.5:4b-q4_K_M` (GPU). A set `OLLAMA_DEFAULT_MODEL` is kept.
- **JupyterLab runs an image built on the server** (`images/jupyter/`, locked package versions) instead of installing packages when it starts. The `jupyter-packages` volume is gone.

### Changed

- **Stacks on one server now talk over a shared `ai-engineering-lab` network,** by container name, instead of through the host's published ports. Servers installed earlier keep working; run each stack's installer again to move it over (it restarts the stack): the services first, then what calls them. See `docs/CONTAINER-NETWORKING.md`.
- Running a stack's installer again now applies changed definitions to services that are already running, for every stack.

### Added

- **Pipelines stack** (Airflow 3 with the LocalExecutor: API server, scheduler, DAG processor and triggerer). The image is built on the server from `images/pipelines/` (dbt Core with the PostgreSQL adapter, dlt, Cosmos; locked versions). Installing it creates the `airflow` and `lab` PostgreSQL databases and roles (`lab` has pgvector), generates the Fernet key, JWT secret and admin password into `.env`, and writes `pipelines.env` and the admin password file from them. Airflow is on port 8085. LiteLLM gets an `embed` model (`nomic-embed-text`).
- **Examples** (`examples/`, not installed by the lab): `starter-pipeline` (an Airflow DAG that loads a public dataset with dlt, transforms and tests it with dbt through Cosmos and embeds it into pgvector through LiteLLM; a notebook that answers questions over it; an eval set scored in Langfuse; a GitHub Actions template that runs the evals on pull requests, off until configured) and `mcp-lab-server` (read-only queries on the lab database and the lab catalog over MCP, with tests).
- **Langfuse stack** (Langfuse 4 with ClickHouse and Valkey). Installing it creates the `langfuse` PostgreSQL database and role, uses the `langfuse` bucket of object storage, creates an `ai-lab` project with generated keys in `.env` and turns on LiteLLM's Langfuse callback (re-run `install-llm.sh` or the Langfuse installer to apply it). Its settings are written from `.env` into `langfuse.env` on each install and update. ClickHouse and Valkey are on a private network and not published.
- **Monitoring and Monitoring agent stacks.** Monitoring runs Prometheus, Loki and Grafana (four provisioned dashboards: Hosts, Containers, GPU, Lab stacks; the Grafana admin password is generated into `.env`). The agent runs node-exporter, cAdvisor and Alloy, plus an NVIDIA GPU exporter where the container toolkit is set up. It runs on every server and is never placed or migrated; Prometheus finds agents from the server list. No container mounts the Docker or Podman socket: logs go through the journal and container names come from the cgroup unit (Podman) or a host-written ID-to-name file (Docker). Run `./tests/probe-journal.sh` on a server before relying on logs under Podman or rootless Docker.
- **A swappable S3 provider.** Stacks read object storage only from the `S3_*` variables in `.env`. With `S3_PROVIDER=external` Garage isn't installed, object storage counts as a satisfied dependency, and the installers check the access and create missing buckets. JupyterLab gets `ailab_storage` (boto3, DuckDB, fsspec, Polars, PyIceberg) and now depends on object storage. Run `./scripts/install-jupyter.sh` again to get it. See `docs/OBJECT-STORAGE.md`.
- **Proposed placement with several servers.** **Configure servers** can scan every server over SSH and propose where each stack goes, then lists the ports needed between servers and offers firewall rules limited to the other server's address. See `docs/MULTI-SERVER.md`.
- **Safer defaults on servers that may face the internet.** A new server there publishes the stacks' ports on `127.0.0.1` only (a private address with several servers). **Network access** (`scripts/network-access.sh`) shows and changes it. Existing installs are unchanged until you use it; the header says when their ports are open on an exposed server.
- New installs replace missing or `changeme_` passwords for PostgreSQL, CloudBeaver and Grafana with generated ones.
- **Server scan** (System → **Scan this server**, `scripts/scan-server.sh`, `--json` or `--profile`): reads CPU, memory, disk, GPU, OS, virtualization and provider, network, firewall, runtime and installed stacks without root, and saves them to `~/.config/ai-engineering-lab/server-profile`. The header says when there is no scan or it is out of date. See `docs/SERVER-SCAN.md`.
- **Recommendations from the server scan.** Each stack now has minimum RAM, CPU, disk, architecture and GPU requirements, and the install menus group stacks as **Recommended for this server**, **Also fits**, **Not recommended** (asks first) and **Not supported here**, with the recommended ones pre-selected. Servers without room for the full Tier 1 get **Tier 1 lite** (a 1B model, no JupyterLab).
- **A stack catalog with tiers.** Every stack now says what it is for: tier (`minimum`, `recommended`, `optional`), RAM estimate, learning phase (`1-sql` … `6-mlops`), dependencies, role, skills, the cloud service it teaches, a docs link and a one-line summary, in `scripts/lib-ai-engineering-lab.sh` (`STACK_TIER`, `STACK_RAM_MB`, `STACK_PHASE`, `STACK_DEPENDS`, `STACK_ROLE`, `STACK_SKILLS`, `STACK_CLOUD_EQUIV`, `STACK_DOCS_URL`, `STACK_SUMMARY`). Helpers order a selection by its dependencies (and report cycles), total the RAM and read the host's RAM. Langfuse and Pipelines (Airflow + dbt) are in the catalog as *planned*; they have no installer yet.
- **`scripts/catalog.sh`** prints the catalog as JSON (pure Bash, no `jq`), to stdout or to a file outside the repository.
- **Tier 1 stacks:**
  - **Object storage:** single-node Garage (S3 API on 3900, admin API on `127.0.0.1:3903`). Its secrets and an S3 key are generated into `.env` on first install, and the buckets `lakehouse`, `mlflow` and `langfuse` are created.
  - **LLM gateway:** Ollama (CPU; the NVIDIA GPU is used when the container toolkit is set up: CDI under Podman, the nvidia runtime under Docker) and LiteLLM on port 4000 with its own `litellm` database in PostgreSQL. One model, `OLLAMA_DEFAULT_MODEL` in `.env` (chosen to suit the machine when unset), is pulled on first install and registered in LiteLLM as `default`. Ollama isn't published: apps call LiteLLM.
  - **JupyterLab** (port 8888) on the pinned scipy-notebook image, with DuckDB, dlt, Polars, LangGraph, Pydantic AI, the MCP SDK, Ragas, psycopg and an OpenAI client preconfigured for LiteLLM, plus a quickstart notebook. PyTorch (CUDA) is installed only when a GPU is usable.
  - **PostgreSQL** now has pgvector and `pg_stat_statements` (see Changed).
- **A new dashboard** (port 8090): the catalog grouped by tier and phase with status, ports and links, RAM, dependencies, skills, cloud equivalent and docs link, a RAM budget bar against the host's RAM and the next recommended stack. It is a static site (no framework, no CDN, light and dark) that reads `catalog.json` and a `status.json` snapshot, both written into its volume. Installs, removals, restarts, health checks and updates refresh `status.json`. No container mounts the runtime socket.
- **Install all stacks for this server is now a multi-select.** Each stack shows its tier and RAM; What fits the server as the next step is pre-selected. Missing dependencies are added (and said so), the total is shown against the host's RAM with a warning above 85%, and stacks install in dependency order. On a server with a runtime and no stacks, the header suggests installing Tier 1.
- **Start fresh with Tier 1** (Uninstall / Reset, `scripts/start-fresh.sh`, `--dry-run` to preview): shows the installed stacks with their volumes and images, offers a backup of every volume, asks whether to keep the data volumes (the default) or delete them, removes every installed stack and every image the lab pulled (current and earlier versions'), installs Tier 1 and refreshes the dashboard. The runtime stays installed and active.
- `ensure_env_value`, `ensure_env_secret`, `wait_for_container`, `gpu_apply` and `volume_write_file` in the library, for installers that add settings, wait for health or write files into volumes.

- **One active container runtime.** Podman and Docker can still both be installed, but only the active one (`RUNTIME=`) runs; the other is kept stopped and disabled at boot. Running both caused port clashes, Docker's firewall rules cutting Podman's containers off the network, and containers coming back on their own after a reboot.
  - **Runtime status** (`./scripts/runtime-status.sh`, new under Container runtime): both runtimes side by side (installed, active, running, enabled at boot, containers, volumes, quadlet files) and checks for conflicts, including Podman's `podman-docker` shim and a `DOCKER_HOST` the lab didn't set. Exits 1 when both run containers.
  - **A check before every stack install:** it stops when the other runtime runs containers or a port the stack needs is taken, warns when the other runtime is running or starts at boot, and offers to start the active runtime when it's stopped (`AI_ENGINEERING_LAB_ASSUME_YES=1` says yes without a terminal).
  - **Switching moves the boot state too.** `switch-runtime.sh` enables the new runtime at boot, stops and disables the old one once the stacks are up (never uninstalling it), stops the old runtime's other containers, lists the containers and volumes that stay behind, and recommends a reboot to clear its firewall rules. New `--dry-run` shows all of that without changing anything. A rollback, and `--activate`, keep the same rule.
  - Installing the second runtime (**Install Podman / Install Docker**) leaves it stopped and disabled at boot until you switch to it. `update-runtime.sh` no longer starts the inactive runtime, and **Uninstall / Reset** starts it only while it removes the stacks a switch left there.
  - `docs/CONTAINER-RUNTIME.md` explains the policy and adds runtime status, what doesn't carry over, moving data by hand per stack, Docker and UFW, and a troubleshooting table. The README has a short **Container Runtime** section.
- **The banner is back, and the header stays on screen.** The thin box-drawing banner from before the menu overhaul is restored, framed together with Host and Runtime in a 6-line header that is pinned to the top of the terminal on every screen: menus, prompts and long command output scroll below it. It is redrawn on resize and the terminal is always restored on quit, Ctrl+C or errors.
  - Host shows CPU, RAM and disk use as colored bars; Runtime has a status dot (green, yellow or red).
  - The version and commit sit in the frame's top border; server mode and uptime in the bottom border.
  - Under 80 columns, or without a UTF-8 locale, a compact one-line `AI-LAB` header is used instead. `NO_COLOR` keeps the same layout without colors.
  - `AI_ENGINEERING_LAB_NO_STICKY=1` turns pinning off. It is also off when output isn't a terminal or the terminal is under 20 rows.
- **A docs index,** `docs/README.md`, lists every guide with what it covers. GitHub shows it when you open the `docs/` folder; the dashboard's README tab still shows the project README.
- **CONTRIBUTING.md and SECURITY.md.** How to work on the project (deployment flow, checks, conventions, checklists for adding a stack, changing an image version or the menu), and how to report a security problem privately.
- **CI checks on every push to main and every pull request** (`.github/workflows/lint.yml`): ShellCheck (pinned to v0.11.0), spelling (`cspell`), `docker compose config` for each stack, the quadlets with Podman's generator (`tests/check-quadlets.sh`) and the unit tests in `tests/`.
- **Scheduled backups, with everything configurable in the menu.** New **Backup settings & schedule** sets where backups go, how many to keep, which stacks a scheduled run covers, whether to include settings and a SQL dump, the days and times of the automatic backup and an off-site copy; the values live in `.env` (`BACKUP_DEST`, `MAX_BACKUPS`, `BACKUP_STACKS`, `BACKUP_STATE`, `BACKUP_PG_DUMP`, `BACKUP_DAYS`, `BACKUP_TIMES`, `BACKUP_REMOTE`) and an environment variable still overrides one for a single run. Described in the new `docs/BACKUP.md`.
  - **Schedule:** `backup-schedule.sh enable|disable|apply|status` runs `backup.sh --scheduled` from a systemd user timer (several times a day or only on chosen days; a missed run happens at the next boot). One backup runs at a time. Each run's result is shown in the menu header's Checks line, which warns when the last run failed or no backup succeeded for 3 days.
  - **Backups also hold** `postgresql.sql.gz` (a `pg_dumpall` of the running database, because a volume copied while it runs may not restore cleanly) and `state.tar.gz` (`.env`, the settings file, the server list and image pins, mode 600). `restore.sh --state` puts the settings back on a new server, keeping any file it replaces as `<file>.before-restore-<time>`.
  - **Off-site copy:** with `BACKUP_REMOTE=user@host:/path` each finished backup is copied there with rsync over SSH and the remote keeps the same number of backups. A failed copy keeps the local backup and ends the run in error. `backup.sh --test-remote` and `--push` check the connection and send the newest backup; the menu can also create an SSH key and copy it to the remote.
  - **Disaster recovery** is documented step by step in `docs/BACKUP.md`; the lab doesn't encrypt backups.
- **One server registry shared by every server.** Which server runs which stack now lives in `~/.config/ai-engineering-lab/servers` (a serial number, a `server` line with name, address, SSH user and repo path for each, and a `stack` line per placed stack), and every server keeps an identical copy. There is no primary server: any of them can change it.
  - Saving a change raises the serial and copies the registry to every other server over SSH (`sync-servers.sh`). Each server then updates `POSTGRES_HOST` in its `.env`, refreshes its Dashboard and, when a stack's server changed, its Caddy proxy. A server that can't be reached keeps its old copy and is named in the menu until you run **Sync server list**.
  - A server only takes a copy with a higher serial. A different copy with the same serial (changed on two servers at once) is refused; `sync-servers.sh --force` makes this server's copy the one everywhere, and `--check` compares every copy without changing anything.
  - Server names, addresses, users and paths are validated strictly before they go into SSH commands.
  - `.ai-engineering-lab.conf` keeps only this machine's `THIS_SERVER=` and `DEPLOYMENT_MODE=`. A conf from an older version (`SERVER_COUNT`, `SERVER_<n>_*`) still works until **Configure servers** is run once on any server, which asks for the SSH details the old layout lacks and writes the registry.
- **Add, remove and check servers** (`./scripts/servers.sh`, new menu entry). `add <name> <address>` probes the new server and gives it the list right away, `remove <name>` is refused while stacks are placed on that server unless you pass `--unplace`, and `status` asks every server for its runtime, its stacks' states and its copy of the list, flagging a stack running on a server it isn't placed on. `list` prints the registry.
- **Stale changes are refused.** Configure servers, Migrate a stack and Add/remove a server first ask every other server for its copy and stop if one is newer, or differs at the same serial, so a change made on another server is never overwritten. Servers that can't be reached are only noted. `migrate.sh` checks before it stops anything, and records the move in the registry.

### Changed

- **PostgreSQL runs on `pgvector/pgvector:0.8.7-pg17-trixie`** (still PostgreSQL 17, so existing `postgresql-data` volumes start unchanged) with `pg_stat_statements` preloaded. The installer creates the `vector` and `pg_stat_statements` extensions in `template1` (so new databases have them), `postgres` and `POSTGRES_DB`, which also covers a data volume that already exists. The new image is Debian trixie; a volume created on an older Debian may log a collation-version warning, which `ALTER DATABASE … REFRESH COLLATION VERSION` clears.
- **CloudBeaver replaces pgAdmin** (port 8978 instead of 5050, volume `cloudbeaver-data`). It starts with the database registered; you enter its password once. `.env` gets `CB_ADMIN_NAME` and `CB_ADMIN_PASSWORD` (generated for servers that lack them). Re-running the PostgreSQL installer retires the pgAdmin container and keeps its `pgadmin-data` volume. The Caddy proxy's `pgadmin.` host is now `cloudbeaver.`.
- Service states (`refresh_states`, `all_service_units`) and `remove_stack_keep_data` moved from the menu into the library, so scripts share them.
- The helper image is pinned (`alpine:3.24.4`, was `latest`).
- `upgrade.sh` still never changes PostgreSQL's version; the code that repaired a `postgres:latest` pin written by earlier versions is gone, because such a pin no longer matches the image the repo ships and is ignored.
- Uninstall / Reset also removes the images earlier versions pulled (`postgres:17`, `pgadmin4:9.12`, `alpine:latest`).


- **Back up volumes is now Back up now,** and the restore picker has a **Settings only** entry (`restore.sh --state`). `backup.sh` now refuses an unknown option instead of ignoring it.
- **`BACKUP_DEST` can be set in `.env`.** `backup.sh`, `restore.sh` (and the menu's backup entries) and Uninstall / Reset read `BACKUP_DEST=` from `~/.config/containers/systemd/.env` when it isn't set in the environment, so it no longer has to be exported in every shell. The default is still `/mnt/backup`.
- **The project is now called AI-LAB** (repository and slug `ai-engineering-lab`). The banner, menu header, script titles, `--help`/`--version`, the dashboard page and the Grafana dashboard folder say AI-LAB.
  - Renamed: `homelab.sh` → `ai-engineering-lab.sh`, `scripts/lib-homelab.sh` → `scripts/lib-ai-engineering-lab.sh`, `.homelab.conf` → `.ai-engineering-lab.conf`, `~/.config/homelab/` and `~/.local/state/homelab/` → `…/ai-engineering-lab/`, `HOMELAB_*` variables → `AI_ENGINEERING_LAB_*`, the UFW tag `homelab:` → `ai-engineering-lab:`, backups in `$BACKUP_DEST/homelab-containers` → `$BACKUP_DEST/ai-engineering-lab`.
  - **Moving an existing server over:** commit `fbbc623` renames everything the first time any script runs after `git pull` (the settings file, both folders with a symlink left at each old path, the install-state records and the backup folder). That code has since been removed, so a server set up before the rename must first check out `fbbc623`, run any script once (for example `./scripts/health.sh`), then pull the latest. Rename `HOMELAB_*` overrides to `AI_ENGINEERING_LAB_*` yourself, and delete old `homelab:` firewall rules (`sudo ufw status numbered`, then `sudo ufw delete <n>`) and re-run the stack installers to add them back under the new tag.
  - New installs default to `POSTGRES_DB=ai_engineering_lab` and `PROXY_DOMAIN=ai-engineering-lab.local`. An existing `.env` is not changed.
  - Update any symlink or alias to `homelab.sh` (for example `~/.local/bin/homelab`).
- The kernel version moved from the header to **About / version**, and in multi-server mode the server list now prints under the header instead of inside it, so the pinned header keeps a fixed height.
- gum lists are capped to the space under the header so they never scroll it away.
- `setup-podman.sh` uses `apt-get` instead of `apt`, whose progress bar would reset the pinned header's scroll region.
- `update.sh` reads the images to pull from the stacks' quadlets, so an image tag no longer has to be repeated there. It also copies config files from the same list the install scripts use.
- **README covers both runtimes.** Service management and troubleshooting commands are given for Podman and Docker, the Podman-only diagram is replaced by a capture of the menu, and there are new **Updating**, **Uninstalling** and **Security Notes** sections and a table of contents.
- The dashboard's volume seeding is one shared function, used by both `install-dashboard.sh` and `update.sh`.

### Fixed

- **Removing leftovers no longer touches your own quadlets.** Under Podman, every quadlet no stack owned counted as a leftover, so Uninstall / Reset stopped and deleted ones you wrote, with their containers, networks and mounted files (`--yes` didn't ask). Only the lab's own quadlets count now: those starting with `# Managed by ai-engineering-lab: <file name>`, which every quadlet in the repo now does, and those of the removed MongoDB, Python, JupyterHub, Web Server and Ollama stacks, recognized by file name and contents. A lab quadlet you edited so that it no longer matches is left for you to delete.
- **Leftover removal leaves what's still in use.** A current stack's volumes, containers, networks and services are never removed or offered for deletion, nor is a container, volume or network that one of your own quadlets defines, or a file it mounts from the quadlet directory. `.env`, `.ai-engineering-lab.conf` and other hidden files are never deleted, even if an old quadlet mounted them.
- **A reset no longer stops halfway without the helper image.** With a leftover volume and no `alpine` image on the server, looking up the volume's size ended the script with no message, before any stack was removed.
- **Upgrade no longer breaks PostgreSQL.** It moved PostgreSQL to `postgres:latest`, a new major version that can't start on the stack's data volume. It now leaves PostgreSQL on the repo's `postgres:17` and says why; pgAdmin is still upgraded, and minor releases arrive through Update. A saved pin to `postgres:latest` is removed, with a message, by `upgrade.sh`, `update.sh` or a stack install: the deployed files go back to `postgres:17`, and `upgrade.sh` and `update.sh` restart PostgreSQL.
- **An upgrade made after the repo caught up with an older one now lasts.** With a leftover pin (the server had upgraded to the tag the repo now ships), the next version was recorded against the old tag and the next deploy brought the previous one back. Pins for tags the repo no longer ships are now ignored everywhere.
- **Upgrade only changes the lab's own definitions.** It rewrote every `.container` file naming the image, including your own. It now changes only the lab's stacks on the active runtime: their quadlets under Podman, their compose folders under Docker. Stacks left stopped on the other runtime are no longer rewritten.
- **Hand edits to `image-pins` are handled.** A blank or incomplete last line stopped the script that was deploying files, and a last line with no newline was used for pulls but not applied to the deployed files.
- **Restore no longer destroys data when a backup is damaged.** A volume was emptied before its archive was read, so a damaged or truncated one lost the data and was still reported restored. Each of a stack's archives is now read through before the stack is stopped; if one can't be read, that stack is left as it is. Older plain-folder backups are checked the same way, and an empty volume folder in one no longer empties the volume.
- **A failed restore is reported as failed.** A volume that couldn't be created or filled, or a service that didn't start again, was followed by "restored" and a successful exit. Restore now carries on with the other volumes and stacks, restarts the services, names what failed and ends in error.
- **`restore.sh --from` with a relative path** (such as `--from my-backup`) was taken by the runtime for a volume name, which emptied the volumes being restored. The path is now resolved first.
- **A backup with the runtime unreachable no longer reports success.** Every volume was skipped as "not found", the run said "Backup complete", and its empty folder pushed real backups out of retention. `backup.sh` now stops with an error, and a run that archives nothing saves nothing, removes nothing and ends in error.
- **A failed backup leaves nothing behind.** Archives are written to a hidden folder that gets the backup's name only when the run succeeds, so restore no longer offers a partial backup and retention doesn't count it. Restore also no longer offers empty folders.
- **Backup retention only removes backups.** Any folder in the backup directory counted, and the first by name was removed. Only folders named `YYYYMMDD-HHMMSS` that hold a backup are now counted and removed, never the one just made; a backup made with a `TIMESTAMP` of another form is kept until you delete it. `TIMESTAMP` can't contain `/` or start with a dot.
- **`MAX_BACKUPS=0`** removed every backup, the new one included. A value that isn't a whole number of 1 or more now removes nothing, with a warning.
- `restore.sh --yes` also skips the question when a single stack is picked.
- `restore.sh --help` no longer ends with a line of the script's code.
- **Writing a setting no longer corrupts the file.** Adding a key to a hand-edited `.ai-engineering-lab.conf` or `install-state` with no final newline joined it to the last line, which could break the `RUNTIME=` record. A value containing `&`, `|` or a backslash was also mangled, or failed, when it replaced an older one.
- **A stashed copy of your settings is no longer thrown away.** If a Podman removal was interrupted and `.env` or `.ai-engineering-lab.conf` then existed with other contents, the saved copy was deleted. It now moves to `~/.local/state/ai-engineering-lab/settings-backups/`, and every script names it until you delete it.
- **`BACKUP_DEST` in `.env` keeps quotes that belong to it.** Quotes are removed only when a matching pair encloses the whole value; before, a lone quote at either end was stripped. Windows line endings in `.env` no longer end up in the path.
- **Destroying a stack no longer reports success when removal failed.** A volume held by another container, or a runtime that wasn't working, left data behind while the stack was reported as destroyed. Teardown still carries on past a failure, but it now names whatever is left, ends with an error and, under Docker, keeps the stack's compose folder. `destroy.sh` and Uninstall / Reset go on to the other stacks and then exit with an error. An image another container still uses (dashboard and caddy-proxy share one) is kept without counting as a failure.
- **Uninstall / Reset no longer prunes.** A lab-only reset ran a network prune and an image prune, which also removed unused networks and dangling images the project didn't create. It now removes only what the stacks name, so a dangling image left over from an update stays; the full reset still wipes everything.
- **Uninstall / Reset stops when the runtime can't be queried.** With the daemon down or not answering, `--leftovers` deleted the old definitions, after which their containers and volumes couldn't be found, and a reset could report success with the data still there. It now says what's wrong and removes nothing; `--dry-run` still lists the files. Rootful Docker that needs sudo is asked through sudo, so its leftovers' containers and volumes are found there too.
- **Uninstall / Reset no longer reports success when it couldn't check the inactive runtime.** If that runtime couldn't be started or didn't answer, the stacks a switch left on it were taken to be absent. The reset now says which runtime it couldn't check, names the stack definitions still there, removes everything else and ends in error. A stopped Docker daemon that left its socket behind is now started for the cleanup too.
- **`destroy.sh` checks the runtime first.** It reported "No stacks installed" when it couldn't query the runtime, and before setup said only " is not installed."
- **`destroy.sh`'s "Destroy ALL installed stacks" destroys only installed stacks.** It destroyed every stack assigned to the server, including the volumes of stacks removed with **Keep data**. Uninstall / Reset still removes those.
- `destroy.sh` no longer prints "Destroy complete" after destroying all stacks is declined or the typed `YES` doesn't match.
- `reset.sh --help` no longer ends with a line of the script's code.
- The stack install scripts and `install-gum.sh` now stop with an error if the shared library can't be loaded, instead of carrying on and failing later with a confusing message.
- **`update.sh` skips stacks that aren't installed.** "Update All" used to pull images for every stack and restart their services; under Podman the restart of a stack that wasn't installed failed and stopped the update. Under Docker, updating the dashboard when it wasn't installed created its volumes.
- **Remove runtime finishes when Podman wasn't installed with apt.** A Podman built from source or unpacked from a release (e.g. `/usr/local/bin/podman`) made verification fail with no way to finish. It now asks whether to delete that binary and its files next to it. Packages that were removed earlier but not purged are now purged, and Podman's other loaded units (such as `podman-user-wait-network-online.service`) are stopped.
- `update.sh` now also refreshes Grafana's `grafana-dashboards.yml` provisioning file; before, only a fresh install copied it.

### Removed

- **The old dashboard:** its Caddy reverse proxy to the other services, the README and docs tabs (and `marked`, `purify`), `config.json`, the `dashboard-config` volume and `seed_dashboard_volumes`. The new dashboard replaces them; installing it clears what the old one left in `dashboard-app` and removes `dashboard-config`.
- pgAdmin (see Changed).
- `IMPLEMENTATION-PLAN.md`, the finished plan for the menu overhaul. Every step was done; it stays in the git history.

### Changed

- CI runs the lint checks in one job and the unit tests in a second, parallel one. It skips draft pull requests and cancels runs that a newer push replaces.

## 0.3.0 — 2026-11-23

### Changed

- **`upgrade.sh` no longer edits files in the repository.** It used to write new image tags into `scripts/lib-homelab.sh`, `scripts/update.sh` and the repo's quadlets and compose files. That left local changes on the server, which made the next `git pull` conflict.
  - It now records each version it chooses in `~/.config/homelab/image-pins`, outside the repo, and updates only the deployed quadlets or compose files.
  - The pins are applied whenever a stack is installed or updated, and `update.sh` pulls the pinned versions.
  - When the repo later commits a newer default tag, the server's older pin is ignored automatically.
- **The menu installs gum on first start.** If gum is missing, `./homelab.sh` installs it from Charm's apt repository (needs sudo) and restarts itself with gum's arrow-key menus.
  - If the install fails or you cancel it, the menu continues in plain mode and doesn't try again. Run `./scripts/install-gum.sh` to install it later.
  - `HOMELAB_NO_GUM=1` skips the install.
- **`install-gum.sh` is all or nothing.** It downloads and checks Charm's key before changing apt, refreshes only Charm's source, and removes the source and key again if the install fails or is interrupted. `--yes` installs without asking, or does nothing if gum is already installed.

## 0.2.0 — 2026-11-22

### Removed

- **Five stacks: MongoDB, Python Backend, JupyterHub, Web Server (Caddy + Node.js) and Ollama.** This removes:
  - their quadlets, compose files, configs and install scripts
  - their entries in `scripts/lib-homelab.sh` (menus, header, health, backup, update and upgrade)
  - the Caddy Proxy subdomains `jupyter.`, `web.`, `ollama.` and `python.`
  - the Dashboard tiles and health checks for those services
  - the `MONGO_*`, `JUPYTER_TOKEN`, `MONGO_HOST` and `OLLAMA_HOST` variables in `.env.example`
  - the guides `docs/OLLAMA.md` and `docs/PYTHON-BACKEND.md`, and the sample app in `examples/python-fastapi/`

  The lab now has four stacks: PostgreSQL + pgAdmin, Dashboard, Caddy Proxy (TLS) and Monitoring. Caddy Proxy is a separate stack from the removed Web Server and stays.
- Helpers that only those stacks used:
  - `set_compose_overrides` (the GPU compose override)
  - the locally built image handling in `upgrade.sh`
  - the Dockerfile base-image cleanup in `reset.sh`
- Ports these stacks used are no longer opened or listed: 8000, 8080, 8100, 11434 and 27017.

### Added

- **Leftover cleanup for servers that already ran a removed stack.** A server updated with `git pull` still has those stacks' deployed quadlet files (or compose project folders), and their containers keep running. The rest of the menu no longer sees them.
  - The header's Checks line now flags them as *leftovers of removed stacks*.
  - **Uninstall / Reset → Remove leftovers** (`./scripts/reset.sh --leftovers`) stops and removes their units, containers, networks, definitions and mounted config files.
  - **Their volumes are never deleted unasked.** Each one is listed with its size and gets its own yes/no prompt. Under `--yes` they are kept, and the command to remove each one by hand is printed.
  - The full Uninstall / Reset and its dry run include them too.
  - Detection works from what is deployed: any quadlet file or compose project folder that no current stack owns counts as a leftover. It does not use a list of old stack names.

### Upgrading a server that ran a removed stack

1. `git pull` in the repo clone on the server.
2. Run `./homelab.sh` and choose **Uninstall / Reset → Remove leftovers**. Use `./scripts/reset.sh --leftovers --dry-run` to preview first.
3. Answer the per-volume questions. The menu's backup no longer covers the removed stacks, so to keep the data, export the volume first, for example `podman volume export <volume> > <volume>.tar`.
4. Firewall rules tagged `homelab:` for the old ports stay until you delete them (`sudo ufw status numbered`, then `sudo ufw delete <n>`) or run a full Uninstall / Reset.
