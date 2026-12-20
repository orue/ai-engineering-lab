#!/usr/bin/env bash
# lib-ai-engineering-lab.sh — Shared helper functions and stack data for ai-engineering-lab
# Source this file from all scripts in scripts/.
# Its data arrays are read by the scripts that source it, not here.
# shellcheck disable=SC2034

AI_ENGINEERING_LAB_CONF="${AI_ENGINEERING_LAB_CONF:-$HOME/.config/containers/systemd/.ai-engineering-lab.conf}"

# .env and .ai-engineering-lab.conf live in the Podman quadlet dir for historical reasons.
# Docker reuses the same files (symlinked into each compose project dir).
AI_ENGINEERING_LAB_SETTINGS_DIR="$HOME/.config/containers/systemd"
AI_ENGINEERING_LAB_ENV_FILE="$AI_ENGINEERING_LAB_SETTINGS_DIR/.env"

# The network stacks share, so one reaches another by container name. It
# belongs to no stack: removing a stack leaves it, reset.sh removes it.
AI_ENGINEERING_LAB_NETWORK="ailab-net"

# Where Docker compose projects are deployed (one subdir per stack).
COMPOSE_DEPLOY_DIR="${COMPOSE_DEPLOY_DIR:-$HOME/.config/ai-engineering-lab/compose}"

# Image versions upgrade.sh chose on this server, kept outside the repo so
# `git pull` never conflicts with them. One "<repo ref> <chosen ref>" per line.
AI_ENGINEERING_LAB_IMAGE_PINS="${AI_ENGINEERING_LAB_IMAGE_PINS:-$HOME/.config/ai-engineering-lab/image-pins}"

# Which server runs which stack, the same on every server (see "Server
# registry" below). Outside ~/.config/containers, which a Podman removal deletes.
AI_ENGINEERING_LAB_SERVERS="${AI_ENGINEERING_LAB_SERVERS:-$HOME/.config/ai-engineering-lab/servers}"

# The repo this library belongs to.
_AI_ENGINEERING_LAB_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# The server scan and its saved profile.
source "$_AI_ENGINEERING_LAB_REPO/scripts/lib-server-profile.sh"
# What to install there.
source "$_AI_ENGINEERING_LAB_REPO/scripts/lib-recommend.sh"
# Where ports are published, and new passwords.
source "$_AI_ENGINEERING_LAB_REPO/scripts/lib-access.sh"
# Object storage: Garage or an external S3 provider.
# shellcheck source=lib-s3.sh
source "$_AI_ENGINEERING_LAB_REPO/scripts/lib-s3.sh"
# shellcheck source=lib-placement.sh
source "$_AI_ENGINEERING_LAB_REPO/scripts/lib-placement.sh"

# ──────────────────────────────────────────────────────────────
# Colors — Catppuccin Macchiato palette (256-color approximations)
# ──────────────────────────────────────────────────────────────

: "${RED:=\033[38;5;211m}"        # Catppuccin Red (#ed8796)
: "${GREEN:=\033[38;5;150m}"      # Catppuccin Green (#a6da95)
: "${YELLOW:=\033[38;5;222m}"     # Catppuccin Yellow (#eed49f)
: "${BLUE:=\033[38;5;111m}"       # Catppuccin Blue (#8aadf4)
: "${MAUVE:=\033[38;5;183m}"      # Catppuccin Mauve (#c6a0f6)
: "${CYAN:=\033[38;5;116m}"       # Catppuccin Teal (#8bd5ca)
: "${MAGENTA:=\033[38;5;183m}"    # Alias for Mauve
: "${LAVENDER:=\033[38;5;147m}"   # Catppuccin Lavender (#b7bdf8)
: "${WHITE:=\033[38;5;252m}"      # Catppuccin Text (#cad3f5)
: "${DIM:=\033[38;5;243m}"        # Catppuccin Overlay0 (#6e738d)
: "${BOLD:=\033[1m}"
: "${NC:=\033[0m}"

# No colors when asked (https://no-color.org), on dumb terminals, or when
# output isn't a terminal (piped to a file or pager).
if [ -n "${NO_COLOR:-}" ] || [ "${TERM:-}" = "dumb" ] || [ ! -t 1 ]; then
    RED="" GREEN="" YELLOW="" BLUE="" MAUVE="" CYAN="" MAGENTA="" LAVENDER="" WHITE="" DIM="" BOLD="" NC=""
fi

# ──────────────────────────────────────────────────────────────
# Gum detection and Catppuccin Macchiato theme
# ──────────────────────────────────────────────────────────────

# AI_ENGINEERING_LAB_NO_GUM=1 forces the plain numbered menus.
HAS_GUM=false
if [ -z "${AI_ENGINEERING_LAB_NO_GUM:-}" ] && command -v gum &>/dev/null; then
    HAS_GUM=true
fi

if [ "$HAS_GUM" = true ]; then
    # Catppuccin Macchiato theme for gum components
    export GUM_CHOOSE_CURSOR_FOREGROUND="183"       # Mauve
    export GUM_CHOOSE_SELECTED_FOREGROUND="150"      # Green
    export GUM_CHOOSE_HEADER_FOREGROUND="111"        # Blue
    export GUM_CONFIRM_PROMPT_FOREGROUND="252"       # Text
    export GUM_CONFIRM_SELECTED_FOREGROUND="0"       # Base (dark bg text)
    export GUM_CONFIRM_SELECTED_BACKGROUND="150"     # Green bg
    export GUM_CONFIRM_UNSELECTED_FOREGROUND="243"   # Overlay0
    export GUM_SPIN_SPINNER_FOREGROUND="183"         # Mauve
    export GUM_SPIN_TITLE_FOREGROUND="252"           # Text
    export GUM_INPUT_CURSOR_FOREGROUND="183"         # Mauve
    export GUM_INPUT_PROMPT_FOREGROUND="111"         # Blue
    export GUM_INPUT_PLACEHOLDER_FOREGROUND="243"    # Overlay0
    export GUM_FILTER_INDICATOR_FOREGROUND="183"     # Mauve
    export GUM_FILTER_MATCH_FOREGROUND="150"         # Green
    export GUM_FILTER_HEADER_FOREGROUND="111"        # Blue
    export GUM_FILTER_PROMPT_FOREGROUND="183"        # Mauve
fi

# ──────────────────────────────────────────────────────────────
# Stack data — single source of truth
# All comma-separated. Use IFS=',' to split when needed.
# ──────────────────────────────────────────────────────────────

# The installable stacks, in menu order. A stack file in scripts/stacks/ with
# STACK_STATUS available is added before dashboard (see "Stack files" below).
STACK_ORDER=("postgres" "object-storage" "llm" "jupyter" "langfuse" "pipelines" "dashboard" "monitoring" "monitoring-agent")

# Containers a stack deploys only in some setups (an NVIDIA GPU): they are in
# STACK_QUADLETS and the compose.gpu.yaml, not in STACK_SERVICES or STACK_IMAGES.
declare -A STACK_OPTIONAL_CONTAINERS=([monitoring-agent]="ailab-gpu-exporter")

# Stacks that run on every server that has one of the lab's stacks, not on one
# server the registry names: they are never placed, migrated or moved, and
# is_local_stack is always true for them. PLACEABLE_STACKS is STACK_ORDER
# without them.
PER_SERVER_STACKS=("monitoring-agent")
PLACEABLE_STACKS=()  # filled once the stack files are loaded
stack_per_server() { [[ " ${PER_SERVER_STACKS[*]} " == *" $1 "* ]]; }

# Stacks in the catalog that have no installer yet. They have catalog data
# and show up as "coming soon", but no install or health code knows them: they
# are not in STACK_ORDER. Each is a stack file in scripts/stacks/ with
# STACK_STATUS planned; the loader fills both of these.
PLANNED_STACKS=()
declare -A PLANNED_STACK_NAMES=()

declare -A STACK_NAMES=(
    [postgres]="PostgreSQL + pgAdmin"
    [object-storage]="Object storage (Garage)"
    [llm]="LLM gateway (Ollama + LiteLLM)"
    [jupyter]="JupyterLab"
    [langfuse]="Langfuse (LLM observability)"
    [pipelines]="Pipelines (Airflow + dbt)"
    [dashboard]="Dashboard"
    [monitoring]="Monitoring (Grafana + Loki)"
    [monitoring-agent]="Monitoring agent"
)

declare -A STACK_DESCRIPTIONS=(
    [postgres]="Database (pgvector) + admin UI"
    [object-storage]="S3-compatible storage"
    [llm]="Local models behind one API"
    [jupyter]="Notebooks with the AI/data libraries"
    [langfuse]="Traces and costs of every LLM call"
    [pipelines]="Scheduled pipelines with Airflow, dbt and dlt"
    [dashboard]="Catalog and status page"
    [monitoring]="Metrics, logs and dashboards"
    [monitoring-agent]="Metrics and log collector for this server"
)

declare -A STACK_SERVICES=(
    [postgres]="ailab-postgres.service,ailab-pgadmin.service"
    [object-storage]="ailab-garage.service"
    [llm]="ailab-ollama.service,ailab-litellm.service"
    [jupyter]="ailab-jupyter.service"
    [langfuse]="ailab-clickhouse.service,ailab-valkey.service,ailab-langfuse-worker.service,ailab-langfuse-web.service"
    [pipelines]="ailab-airflow-api.service,ailab-airflow-scheduler.service,ailab-airflow-dag-processor.service,ailab-airflow-triggerer.service"
    [dashboard]="ailab-dashboard.service"
    [monitoring]="ailab-prometheus.service,ailab-loki.service,ailab-grafana.service"
    [monitoring-agent]="ailab-node-exporter.service,ailab-cadvisor.service,ailab-alloy.service"
)

declare -A STACK_QUADLETS=(
    [postgres]="ailab-postgres.container,ailab-pgadmin.container,ailab-postgres-data.volume,ailab-pgadmin-data.volume,ailab-postgres.network"
    [object-storage]="ailab-garage.container,ailab-garage-data.volume,ailab-garage-meta.volume,ailab-object-storage.network"
    [llm]="ailab-ollama.container,ailab-litellm.container,ailab-ollama-data.volume,ailab-llm.network"
    [jupyter]="ailab-jupyter.container,ailab-jupyter-work.volume,ailab-jupyter.network"
    [langfuse]="ailab-clickhouse.container,ailab-valkey.container,ailab-langfuse-worker.container,ailab-langfuse-web.container,ailab-clickhouse-data.volume,ailab-valkey-data.volume,ailab-langfuse.network"
    [pipelines]="ailab-airflow-api.container,ailab-airflow-scheduler.container,ailab-airflow-dag-processor.container,ailab-airflow-triggerer.container,ailab-airflow-dags.volume,ailab-airflow-logs.volume,ailab-pipelines.network"
    [dashboard]="ailab-dashboard.container,ailab-dashboard-app.volume,ailab-dashboard.network"
    [monitoring]="ailab-prometheus.container,ailab-loki.container,ailab-grafana.container,ailab-prometheus-data.volume,ailab-loki-data.volume,ailab-grafana-data.volume,ailab-monitoring.network"
    [monitoring-agent]="ailab-node-exporter.container,ailab-cadvisor.container,ailab-alloy.container,ailab-gpu-exporter.container,ailab-alloy-data.volume,ailab-agent.network"
)

declare -A STACK_VOLUMES=(
    [postgres]="ailab-postgres-data,ailab-pgadmin-data"
    [object-storage]="ailab-garage-data,ailab-garage-meta"
    [llm]="ailab-ollama-data"
    [jupyter]="ailab-jupyter-work"
    [langfuse]="ailab-clickhouse-data,ailab-valkey-data"
    [pipelines]="ailab-airflow-dags,ailab-airflow-logs"
    [dashboard]="ailab-dashboard-app"
    [monitoring]="ailab-prometheus-data,ailab-loki-data,ailab-grafana-data"
    [monitoring-agent]="ailab-alloy-data"
)

# Networks the stack itself owns: the non-external "name:" values in its
# compose files, in file order (the shared ailab-net belongs to no stack and is
# never listed). Empty when the stack owns none. destroy_stack, reset.sh and
# the leftovers scan find a stack's networks here.
declare -A STACK_NETWORKS=(
    [postgres]="ailab-postgres"
    [object-storage]="ailab-object-storage"
    [llm]="ailab-llm"
    [jupyter]="ailab-jupyter"
    [langfuse]="ailab-langfuse"
    [pipelines]="ailab-pipelines"
    [dashboard]="ailab-dashboard"
    [monitoring]="ailab-monitoring"
    [monitoring-agent]="ailab-agent"
)

declare -A STACK_IMAGES=(
    [postgres]="docker.io/pgvector/pgvector:0.8.7-pg17-trixie,docker.io/dpage/pgadmin4:9.20"
    [object-storage]="docker.io/dxflrs/garage:v2.6.0"
    [llm]="docker.io/ollama/ollama:0.40.21,ghcr.io/berriai/litellm:v1.112.2"
    [jupyter]="localhost/ailab-jupyter:2026-12-03"
    [langfuse]="docker.io/clickhouse/clickhouse-server:26.3.62.3,docker.io/valkey/valkey:8.1.4-alpine,docker.langfuse.com/langfuse/langfuse-worker:4.95.0,docker.langfuse.com/langfuse/langfuse:4.95.0"
    [pipelines]="localhost/ailab-pipelines:2026-12-09"
    [dashboard]="localhost/ailab-dashboard:2026-12-16"
    [monitoring]="quay.io/prometheus/prometheus:v3.16.0,docker.io/grafana/loki:3.7.11,docker.io/grafana/grafana:13.3.2"
    [monitoring-agent]="quay.io/prometheus/node-exporter:v1.13.1,ghcr.io/google/cadvisor:v0.61.1,docker.io/grafana/alloy:v1.22.0"
)

# Config files an install script copies into ~/.config/containers/systemd/
# (beyond the quadlets themselves). Removed by destroy_stack. Stacks that seed
# their config into a volume instead (dashboard) have no entry
# here.
declare -A STACK_CONFIG_FILES=(
    [postgres]="pgadmin-servers.json"
    [object-storage]="garage.toml"
    [llm]="litellm-config.yaml"
    [jupyter]="10-lab-openai.sh,ailab_storage.py"
    [langfuse]="langfuse.env"
    [pipelines]="pipelines.env,airflow-passwords.json"
    [monitoring]="prometheus.yml,prometheus-rules.yml,prometheus-agents.json,loki.yaml,grafana-datasources.yml,grafana-dashboards.yml,grafana-dash-hosts.json,grafana-dash-containers.json,grafana-dash-gpu.json,grafana-dash-stacks.json"
    [monitoring-agent]="config.alloy"
)

# Helper images pulled by install scripts (not by any quadlet) for one-shot
# volume seeding. Removed by reset.sh.
# rclone checks an external S3 provider (lib-s3.sh).
RCLONE_IMAGE="docker.io/rclone/rclone:1.76.0"
HELPER_IMAGES=("docker.io/library/alpine:3.24.4" "$RCLONE_IMAGE"
    # What the lab's own images are built from.
    "quay.io/jupyter/scipy-notebook:2026-12-03" "quay.io/jupyter/pytorch-notebook:cuda12-2026-12-03"
    "docker.io/apache/airflow:3.3.2")

# Images earlier versions of the lab pulled and no stack names any more.
# start-fresh.sh removes them with the rest.
LEGACY_IMAGES=("docker.io/library/postgres:17" "docker.io/dpage/pgadmin4:9.12" "docker.io/dbeaver/cloudbeaver:26.3.0" "docker.io/library/alpine:latest")

declare -A STACK_SCRIPTS=(
    [postgres]="install-postgres.sh"
    [object-storage]="install-object-storage.sh"
    [llm]="install-llm.sh"
    [jupyter]="install-jupyter.sh"
    [langfuse]="install-langfuse.sh"
    [pipelines]="install-pipelines.sh"
    [dashboard]="install-dashboard.sh"
    [monitoring]="install-monitoring.sh"
    [monitoring-agent]="install-monitoring-agent.sh"
)

# ──────────────────────────────────────────────────────────────
# Catalog — what each stack is for, for the install menu, catalog.sh and the
# dashboard. Every stack in STACK_ORDER and PLANNED_STACKS needs an entry in
# each array, except where noted.
#   STACK_STATUS     available (in STACK_ORDER) | planned (in PLANNED_STACKS)
#   STACK_RAM_MB     estimated steady-state RAM of the whole stack
#   STACK_PHASE      1-database 2-pipelines 3-lakehouse 4-streaming 5-ai 6-mlops,
#                    or platform (runs the lab; not a learning phase)
#   STACK_DEPENDS    stacks that must be installed first (comma-separated; optional)
#   STACK_ROLE       data | ai | platform (suggests a server in multi-server mode)
#   STACK_SKILLS     short skill tags (comma-separated)
#   STACK_CLOUD_EQUIV  the cloud service it teaches ("-" for none)
#   STACK_DOCS_URL   upstream documentation
#   STACK_SUMMARY    one sentence
# Only where they apply:
#   STACK_WEB_UI     services whose UI or API must not face the internet without
#                    a login (filled when a stack becomes available)
#   STACK_BOOKS      reading suggestions (comma-separated)
#   STACK_S3_TESTED  the S3 providers it was run against: garage | garage,external
# Hardware requirements are in lib-recommend.sh.
# ──────────────────────────────────────────────────────────────

declare -A STACK_STATUS=(
    [postgres]=available
    [object-storage]=available
    [llm]=available
    [jupyter]=available
    [langfuse]=available
    [pipelines]=available
    [dashboard]=available
    [monitoring]=available
    [monitoring-agent]=available
)

declare -A STACK_RAM_MB=(
    [postgres]=3000
    [object-storage]=500
    [llm]=5000
    [jupyter]=3000
    [dashboard]=100
    [langfuse]=6000
    [pipelines]=4000
    [monitoring]=2000
    [monitoring-agent]=500
)

declare -A STACK_PHASE=(
    [postgres]="1-database"
    [object-storage]="3-lakehouse"
    [llm]="5-ai"
    [jupyter]="5-ai"
    [dashboard]="platform"
    [langfuse]="5-ai"
    [pipelines]="2-pipelines"
    [monitoring]="6-mlops"
    [monitoring-agent]="6-mlops"
)

declare -A STACK_DEPENDS=(
    [llm]="postgres"
    [jupyter]="llm,postgres,object-storage"
    [langfuse]="postgres,object-storage"
    [pipelines]="postgres"
    [monitoring-agent]="monitoring"
)

declare -A STACK_WEB_UI=(
    [postgres]="ailab-pgadmin.service"
    [object-storage]="ailab-garage.service"
    [llm]="ailab-litellm.service"
    [jupyter]="ailab-jupyter.service"
    [langfuse]="ailab-langfuse-web.service"
    [pipelines]="ailab-airflow-api.service"
    [dashboard]="ailab-dashboard.service"
    [monitoring]="ailab-grafana.service"
)

declare -A STACK_BOOKS=()

# pull (the default) or build: an image built here from STACK_BUILD_FILES
# (Dockerfile,lock file), relative to the repository.
declare -A STACK_BUILD=([jupyter]=build [pipelines]=build [dashboard]=build)
declare -A STACK_BUILD_FILES=(
    [jupyter]="images/jupyter/Dockerfile,images/jupyter/requirements.lock"
    [pipelines]="images/pipelines/Dockerfile,images/pipelines/requirements.lock,images/pipelines/ailab-api"
    [dashboard]="images/dashboard/Dockerfile,dashboard/package-lock.json"
)
# The folder a build reads, when it isn't images/<stack>/.
declare -A STACK_BUILD_CONTEXT=([dashboard]=dashboard)
# The image each build starts from, and the one used with a usable NVIDIA GPU.
declare -A STACK_BASE_IMAGE=([jupyter]="quay.io/jupyter/scipy-notebook:2026-12-03" [pipelines]="docker.io/apache/airflow:3.3.2" [dashboard]="docker.io/library/caddy:2.11.2-alpine")
declare -A STACK_BASE_IMAGE_GPU=([jupyter]="quay.io/jupyter/pytorch-notebook:cuda12-2026-12-03")

declare -A STACK_S3_TESTED=(
    [jupyter]="garage"
    [langfuse]="garage"
)

declare -A STACK_ROLE=(
    [postgres]=data
    [object-storage]=data
    [llm]=ai
    [jupyter]=ai
    [dashboard]=platform
    [langfuse]=ai
    [pipelines]=data
    [monitoring]=platform
    [monitoring-agent]=platform
)

declare -A STACK_SKILLS=(
    [postgres]="sql,data-modeling,vector-search,query-tuning"
    [object-storage]="object-storage,s3-api,data-lake"
    [llm]="llm-serving,api-gateway,model-routing"
    [jupyter]="python,data-analysis,agents,rag-evaluation"
    [dashboard]="platform-engineering,observability"
    [langfuse]="llm-observability,tracing,evaluation"
    [pipelines]="orchestration,dbt,data-pipelines"
    [monitoring]="metrics,dashboards,logs,alerting"
    [monitoring-agent]="metrics-collection,log-shipping"
)

declare -A STACK_CLOUD_EQUIV=(
    [postgres]="RDS / Aurora"
    [object-storage]="S3"
    [llm]="Bedrock / Azure OpenAI"
    [jupyter]="SageMaker Studio"
    [dashboard]="-"
    [langfuse]="LangSmith"
    [pipelines]="MWAA / Composer"
    [monitoring]="CloudWatch"
    [monitoring-agent]="CloudWatch agent"
)

declare -A STACK_DOCS_URL=(
    [postgres]="https://www.postgresql.org/docs/17/"
    [object-storage]="https://garagehq.deuxfleurs.fr/documentation/"
    [llm]="https://docs.litellm.ai/"
    [jupyter]="https://jupyterlab.readthedocs.io/"
    [dashboard]="https://caddyserver.com/docs/"
    [langfuse]="https://langfuse.com/docs"
    [pipelines]="https://airflow.apache.org/docs/"
    [monitoring]="https://grafana.com/docs/"
    [monitoring-agent]="https://grafana.com/docs/alloy/latest/"
)

declare -A STACK_SUMMARY=(
    [postgres]="PostgreSQL 17 with pgvector and pg_stat_statements, plus pgAdmin to manage it."
    [object-storage]="Garage, a single-node S3-compatible store with ready-made buckets."
    [llm]="Ollama runs local models; LiteLLM puts one OpenAI-compatible API in front of them."
    [jupyter]="JupyterLab with DuckDB, dlt, Polars, LangGraph, Pydantic AI, MCP and Ragas, wired to the gateway."
    [dashboard]="This catalog: what is installed, what each stack teaches and what to add next."
    [langfuse]="Traces, prompts and evaluations for LLM apps (with ClickHouse and Valkey)."
    [pipelines]="Airflow 3, dbt Core, dlt and Cosmos for scheduled data pipelines."
    [monitoring]="Prometheus, Grafana and Loki for metrics and logs."
    [monitoring-agent]="node-exporter, cAdvisor and Alloy on every server that monitoring watches."
)

# Service-level data: display name, port, protocol per service
# Format: "DisplayName:port:protocol" (port empty = internal only)
declare -A SERVICE_INFO=(
    [ailab-postgres.service]="PostgreSQL:5432:tcp"
    [ailab-pgadmin.service]="pgAdmin:5050:http"
    [ailab-garage.service]="Garage S3:3900:tcp"
    [ailab-ollama.service]="Ollama::none"
    [ailab-litellm.service]="LiteLLM:4000:http"
    [ailab-jupyter.service]="JupyterLab:8888:http"
    [ailab-dashboard.service]="Dashboard:8090:http"
    [ailab-clickhouse.service]="ClickHouse::none"
    [ailab-valkey.service]="Valkey::none"
    [ailab-langfuse-worker.service]="Langfuse worker::none"
    [ailab-langfuse-web.service]="Langfuse:3001:http"
    [ailab-airflow-api.service]="Airflow:8085:http"
    [ailab-airflow-scheduler.service]="Airflow scheduler::none"
    [ailab-airflow-dag-processor.service]="Airflow DAG processor::none"
    [ailab-airflow-triggerer.service]="Airflow triggerer::none"
    [ailab-prometheus.service]="Prometheus:9090:http"
    [ailab-loki.service]="Loki:3100:tcp"
    [ailab-grafana.service]="Grafana:3000:http"
    [ailab-node-exporter.service]="Node exporter:9100:tcp"
    [ailab-cadvisor.service]="cAdvisor:9180:tcp"
    [ailab-alloy.service]="Alloy::none"
)

# UFW port rules per service: its SERVICE_INFO port, then any more it publishes
# that need opening, as one ufw port spec ("6333,6334/tcp").
declare -A SERVICE_UFW_PORTS=(
    [ailab-postgres.service]="5432/tcp"
    [ailab-pgadmin.service]="5050/tcp"
    [ailab-garage.service]="3900/tcp"
    [ailab-litellm.service]="4000/tcp"
    [ailab-jupyter.service]="8888/tcp"
    [ailab-dashboard.service]="8090/tcp"
    [ailab-grafana.service]="3000/tcp"
    [ailab-langfuse-web.service]="3001/tcp"
    [ailab-airflow-api.service]="8085/tcp"
)
# Published but with no password: never opened to everyone. Between servers the
# server list opens them to the other server's address only (lib-placement.sh).
SERVICE_UFW_EXEMPT=(ailab-prometheus.service ailab-loki.service ailab-node-exporter.service ailab-cadvisor.service)

# Which runtimes a stack works on, "podman,docker" when unset (stack_supports).
declare -A STACK_RUNTIMES=()

# ──────────────────────────────────────────────────────────────
# Stack files — scripts/stacks/<stack>.sh, one per stack that isn't above.
# Each sets its own keys in the arrays above and in lib-recommend.sh
# (STACK_NAMES[<stack>]=..., STACK_MIN_RAM_MB[<stack>]=...), may append to
# CROSS_CALLS (lib-placement.sh) and may define write_<stack>_env (a "-" in
# the name becomes "_"). STACK_STATUS decides where it goes:
#   available  into STACK_ORDER, before dashboard, by STACK_PHASE then name
#   planned    into PLANNED_STACKS (same order); its STACK_NAMES entry moves
#              to PLANNED_STACK_NAMES
# Loaded here: after every array is declared, before anything is derived from
# STACK_ORDER. AI_ENGINEERING_LAB_STACKS_DIR points elsewhere, for tests.
# ──────────────────────────────────────────────────────────────

AI_ENGINEERING_LAB_STACKS_DIR="${AI_ENGINEERING_LAB_STACKS_DIR:-$_AI_ENGINEERING_LAB_REPO/scripts/stacks}"

# Load the stack files and fill STACK_ORDER, PLANNED_STACKS and
# PLACEABLE_STACKS. Top-level code, not a function: a stack file's
# assignments must reach the global arrays.
_stack_files_available=() _stack_files_planned=()
for _stack_file in "$AI_ENGINEERING_LAB_STACKS_DIR"/*.sh; do
    [ -f "$_stack_file" ] || continue
    _stack_key=$(basename "$_stack_file" .sh)
    if [[ " ${STACK_ORDER[*]} " == *" $_stack_key "* ]]; then
        echo "ai-engineering-lab: $_stack_file ignored: $_stack_key is a built-in stack" >&2
        continue
    fi
    # shellcheck source=/dev/null
    source "$_stack_file"
    case "${STACK_STATUS[$_stack_key]:-}" in
        available) _stack_files_available+=("${STACK_PHASE[$_stack_key]:-} $_stack_key") ;;
        planned)
            _stack_files_planned+=("${STACK_PHASE[$_stack_key]:-} $_stack_key")
            if [ -n "${STACK_NAMES[$_stack_key]:-}" ]; then
                PLANNED_STACK_NAMES[$_stack_key]="${STACK_NAMES[$_stack_key]}"
                unset "STACK_NAMES[$_stack_key]"
            fi
            ;;
        *) echo "ai-engineering-lab: $_stack_file ignored: STACK_STATUS[$_stack_key] must be available or planned" >&2 ;;
    esac
done
if [ ${#_stack_files_available[@]} -gt 0 ]; then
    _stack_order=()
    for _s in "${STACK_ORDER[@]}"; do
        if [ "$_s" = dashboard ]; then
            while read -r _ _stack_key; do _stack_order+=("$_stack_key"); done \
                < <(printf '%s\n' "${_stack_files_available[@]}" | LC_ALL=C sort)
        fi
        _stack_order+=("$_s")
    done
    STACK_ORDER=("${_stack_order[@]}")
fi
if [ ${#_stack_files_planned[@]} -gt 0 ]; then
    while read -r _ _stack_key; do PLANNED_STACKS+=("$_stack_key"); done \
        < <(printf '%s\n' "${_stack_files_planned[@]}" | LC_ALL=C sort)
fi
for _s in "${STACK_ORDER[@]}"; do
    [[ " ${PER_SERVER_STACKS[*]} " == *" $_s "* ]] || PLACEABLE_STACKS+=("$_s")
done
unset _s _stack_file _stack_key _stack_order _stack_files_available _stack_files_planned

# A stack key written by an earlier version (server list, BACKUP_STACKS).
current_stack_key() {
    case "$1" in postgresql) echo postgres ;; *) echo "$1" ;; esac
}

# ── Catalog helpers ───────────────────────────────────────────

# Every stack the catalog describes: installable ones, then planned ones.
catalog_stacks() { printf '%s\n' "${STACK_ORDER[@]}" "${PLANNED_STACKS[@]}"; }

# The catalog name of a stack, installable or planned.
catalog_name() { echo "${STACK_NAMES[$1]:-${PLANNED_STACK_NAMES[$1]:-$1}}"; }

# Visit one stack after its dependencies. Uses the caller's `state` and `out`.
_deps_visit() {
    local s="$1" d
    local -a deps=()
    case "${state[$s]:-}" in
        done) return 0 ;;
        visiting) echo "Dependency cycle at '$s'" >&2; return 1 ;;
    esac
    if [ -z "${STACK_NAMES[$s]:-}${PLANNED_STACK_NAMES[$s]:-}" ]; then
        echo "Unknown stack '$s'" >&2
        return 1
    fi
    state[$s]="visiting"
    IFS=',' read -ra deps <<< "${STACK_DEPENDS[$s]:-}"
    for d in "${deps[@]}"; do
        [ -n "$d" ] || continue
        _deps_visit "$d" || return 1
    done
    state[$s]="done"
    out+=("$s")
}

# The given stacks plus everything they depend on, one per line, each after
# its dependencies; otherwise in STACK_ORDER. Fails (message on stderr) for an
# unknown stack or a dependency cycle.
stack_deps_resolved() {
    local -A want=() state=()
    local -a out=()
    local s
    for s in "$@"; do want[$s]=1; done
    for s in "${STACK_ORDER[@]}" "${PLANNED_STACKS[@]}"; do
        [ -n "${want[$s]:-}" ] || continue
        _deps_visit "$s" || return 1
        unset "want[$s]"
    done
    # Names in neither list: reported as unknown.
    for s in "${!want[@]}"; do _deps_visit "$s" || return 1; done
    [ ${#out[@]} -eq 0 ] || printf '%s\n' "${out[@]}"
}

# The stacks in "$@" that something in "$@" needs but that aren't in "$@".
stack_deps_missing() {
    local -A have=()
    local s
    for s in "$@"; do have[$s]=1; done
    stack_deps_resolved "$@" | while read -r s; do
        [ -n "${have[$s]:-}" ] || echo "$s"
    done
}

# Estimated steady-state RAM, in MB, of the given stacks together.
stacks_ram_total() {
    local s total=0
    for s in "$@"; do total=$((total + ${STACK_RAM_MB[$s]:-0})); done
    echo "$total"
}

# This machine's RAM in MB (AI_ENGINEERING_LAB_HOST_RAM_MB overrides it, for tests); 0 when unknown.
host_ram_mb() {
    if [ -n "${AI_ENGINEERING_LAB_HOST_RAM_MB:-}" ]; then
        echo "$AI_ENGINEERING_LAB_HOST_RAM_MB"
        return 0
    fi
    awk '/^MemTotal:/ { print int($2 / 1024); found = 1 } END { if (!found) print 0 }' /proc/meminfo 2>/dev/null || echo 0
}

# ── Service states — one batched query, not one call per service ──
# Used by the menu (once per screen) and by write_dashboard_status.

declare -A SVC_STATE=()   # unit -> running | stopped | failed (absent = not installed)
STATES_KNOWN=true         # false when the runtime can't be queried right now
STATES_REASON=""          # why, when STATES_KNOWN=false
RT_STATUS=""              # runtime_status of the active runtime

all_service_units() {
    local stack svc
    local -a svcs
    for stack in "${STACK_ORDER[@]}"; do
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do echo "$svc"; done
    done
}

# States come from the runtime itself (systemctl for Podman's quadlet
# units, `docker ps` for Docker), never from stored config. When the query
# can't run, states are marked unknown instead of "nothing installed".
# Usage: refresh_states [--no-sudo]
# --no-sudo leaves states unknown rather than prompting for a password.
refresh_states() {
    SVC_STATE=()
    STATES_KNOWN=true
    STATES_REASON=""
    RT_STATUS=$(runtime_status)
    case "$RT_STATUS" in
        not-chosen)
            # No runtime set up yet, so nothing can be installed.
            return 0 ;;
        missing)
            STATES_KNOWN=false
            STATES_REASON="$(runtime_name "$AI_ENGINEERING_LAB_RUNTIME") (the active runtime) isn't installed"
            return 0 ;;
        needs-sudo)
            if [ "${1:-}" = "--no-sudo" ]; then
                STATES_KNOWN=false
                STATES_REASON="Docker needs sudo until your docker group membership applies"
                return 0
            fi ;;
        daemon-down)
            STATES_KNOWN=false
            STATES_REASON="the Docker daemon isn't running"
            return 0 ;;
        no-user-systemd)
            STATES_KNOWN=false
            STATES_REASON="no systemd user session (log in as ${USER:-$(id -un)} directly, not via su or sudo)"
            return 0 ;;
    esac

    local out
    if is_docker; then
        if ! out=$(engine ps -a --format '{{.Names}}	{{.State}}' 2>/dev/null); then
            STATES_KNOWN=false
            STATES_REASON="\`docker ps\` failed"
            return 0
        fi
        local name state
        while IFS=$'\t' read -r name state; do
            [ -n "$name" ] || continue
            case "$state" in
                running) SVC_STATE["$name.service"]=running ;;
                restarting|dead) SVC_STATE["$name.service"]=failed ;;
                *) SVC_STATE["$name.service"]=stopped ;;
            esac
        done <<< "$out"
    else
        local -a units
        mapfile -t units < <(all_service_units)
        if ! out=$(systemctl --user show -p Id,LoadState,ActiveState "${units[@]}" 2>/dev/null); then
            STATES_KNOWN=false
            STATES_REASON="\`systemctl --user\` failed"
            return 0
        fi
        local key val id="" load="" active=""
        while IFS='=' read -r key val; do
            case "$key" in
                Id) id="$val" ;;
                LoadState) load="$val" ;;
                ActiveState) active="$val" ;;
                "")
                    if [ -n "$id" ] && [ "$load" = "loaded" ]; then
                        case "$active" in
                            active|reloading|activating) SVC_STATE["$id"]=running ;;
                            failed) SVC_STATE["$id"]=failed ;;
                            *) SVC_STATE["$id"]=stopped ;;
                        esac
                    fi
                    id="" load="" active=""
                    ;;
            esac
        done <<< "$out"$'\n'
    fi
}

# ──────────────────────────────────────────────────────────────
# Container runtime (podman | docker)
#
# Podman and Docker can both be installed; exactly one is the *active*
# runtime, recorded as RUNTIME= in .ai-engineering-lab.conf. The first setup script to
# run records it (record_runtime_setup); installing the second runtime leaves
# it alone. Only switch-runtime.sh changes it afterwards (set_active_runtime).
# That record is the only source of truth: nothing guesses it from what's
# installed. Until setup runs, AI_ENGINEERING_LAB_RUNTIME is empty. DOCKER_MODE= records
# how Docker is set up, whether or not it's the active runtime.
#
# Every script acts on the active runtime through the helpers below. Only
# switch-runtime.sh, uninstall-runtime.sh and reset.sh act on the other one,
# by calling act_as_runtime in their own process (it never writes the record).
#
# Podman stacks are quadlets run by systemd --user. Docker stacks are compose
# projects (compose/<stack>/) named after the stack, with the same container,
# volume and network names, so backups and the STACK_* arrays work for both.
# A "service" (e.g. ailab-postgres.service) is a systemd unit under Podman and the
# container of the same stem under Docker.
# ──────────────────────────────────────────────────────────────

# Read KEY=value from .ai-engineering-lab.conf without sourcing the whole file.
get_config_value() {
    local key="$1"
    [ -f "$AI_ENGINEERING_LAB_CONF" ] || return 1
    local line
    line=$(grep -E "^${key}=" "$AI_ENGINEERING_LAB_CONF" 2>/dev/null | tail -1) || return 1
    [ -n "$line" ] || return 1
    line="${line#*=}"
    line="${line%\"}"; line="${line#\"}"
    echo "$line"
}

# Read KEY=value from .env without sourcing it (it holds credentials). Quotes
# are removed only when a matching pair encloses the whole value, as Docker
# Compose does; any other quote belongs to the value. Podman's --env-file
# (what a quadlet's EnvironmentFile= becomes) removes none.
get_env_value() {
    local key="$1" line
    [ -f "$AI_ENGINEERING_LAB_ENV_FILE" ] || return 1
    line=$(grep -E "^${key}=" "$AI_ENGINEERING_LAB_ENV_FILE" 2>/dev/null | tail -1) || return 1
    [ -n "$line" ] || return 1
    line="${line#*=}"
    line="${line%$'\r'}"   # CRLF line ends: Podman and Compose drop them too
    case "$line" in
        \"*\" | \'*\') line="${line:1:${#line}-2}" ;;
    esac
    echo "$line"
}

# Where backup.sh/restore.sh keep backups: $BACKUP_DEST from the environment,
# else BACKUP_DEST= in .env, else /mnt/backup. A leading ~/ means $HOME.
backup_dest() {
    local dest="${BACKUP_DEST:-}"
    [ -n "$dest" ] || dest=$(get_env_value BACKUP_DEST) || true
    [ -n "$dest" ] || dest="/mnt/backup"
    # shellcheck disable=SC2088  # matching a literal "~/" on purpose
    case "$dest" in "~") dest="$HOME" ;; "~/"*) dest="$HOME/${dest#"~/"}" ;; esac
    echo "$dest"
}

# Does a folder hold backed-up data: a <vol>.tar.gz, or a <vol>/ directory
# (the older backup format)? restore.sh only offers, and backup.sh only
# counts, folders that do.
backup_dir_has_data() {
    [ -n "$(find "$1" -maxdepth 1 -mindepth 1 \( -type d -o \( -name '*.tar.gz' ! -name "$BACKUP_STATE_ARCHIVE" \) \) -print -quit 2>/dev/null)" ]
}

# ── Backup settings ───────────────────────────────────────────
# Kept in .env beside BACKUP_DEST, so the menu, backup.sh and the timer read the
# same values. The environment wins for one run, then .env, then the default.
#   BACKUP_DEST     where backups go (default /mnt/backup; see backup_dest)
#   MAX_BACKUPS     how many to keep, here and off-site (7)
#   BACKUP_STACKS   comma-separated stacks a scheduled run backs up (all)
#   BACKUP_STATE    also save .env, the server list and image pins: yes|no (yes)
#   BACKUP_PG_DUMP  also save a SQL dump of PostgreSQL: yes|no (yes)
#   BACKUP_DAYS     daily, or Mon,Tue,... — when the timer runs (daily)
#   BACKUP_TIMES    HH:MM, comma-separated — when the timer runs (03:00)
#   BACKUP_REMOTE   user@host:/path — copy each backup there over SSH (off)
BACKUP_STATE_ARCHIVE="state.tar.gz"
BACKUP_PG_DUMP_FILE="postgresql.sql.gz"
BACKUP_UNIT="ai-engineering-lab-backup"
BACKUP_UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
AI_ENGINEERING_LAB_BACKUP_STATUS="${AI_ENGINEERING_LAB_BACKUP_STATUS:-${XDG_STATE_HOME:-$HOME/.local/state}/ai-engineering-lab/backup-status}"

backup_default() {
    case "$1" in
        MAX_BACKUPS) echo 7 ;;
        BACKUP_STATE|BACKUP_PG_DUMP) echo yes ;;
        BACKUP_DAYS) echo daily ;;
        BACKUP_TIMES) echo 03:00 ;;
        *) echo "" ;;
    esac
}

backup_setting() {
    local key="$1" val="${!1:-}"
    [ -n "$val" ] || val=$(get_env_value "$key") || true
    [ -n "$val" ] || val=$(backup_default "$key")
    if [ "$key" = BACKUP_STACKS ]; then
        val=$(sed -E 's/(^|[ ,])postgresql($|[ ,])/\1postgres\2/g' <<< "$val")
    fi
    echo "$val"
}

# Exit 0 when <value> is fine for <key>; otherwise print why and exit 1.
backup_validate() {
    local key="$1" val="$2" s
    local -a stack_list
    case "$key" in
        BACKUP_DEST)
            # shellcheck disable=SC2088  # matching a literal "~/" on purpose
            case "$val" in /*|"~/"*) ;; *) echo "Use a full path (/mnt/backup) or one under your home (~/backups)."; return 1 ;; esac
            case "$val" in
                *[:\'\"\\\$\`]*|*$'\n'*) echo "The path can't contain : ' \" \\ \$ or a backtick."; return 1 ;;
            esac ;;
        MAX_BACKUPS)
            [[ "$val" =~ ^[1-9][0-9]{0,8}$ ]] || { echo "Use a whole number, 1 or more."; return 1; } ;;
        BACKUP_STATE|BACKUP_PG_DUMP)
            case "$val" in yes|no) ;; *) echo "Use yes or no."; return 1 ;; esac ;;
        BACKUP_DAYS)
            [[ "$val" =~ ^(daily|(Mon|Tue|Wed|Thu|Fri|Sat|Sun)(,(Mon|Tue|Wed|Thu|Fri|Sat|Sun))*)$ ]] \
                || { echo "Use daily, or days like Mon,Wed,Fri."; return 1; } ;;
        BACKUP_TIMES)
            [[ "$val" =~ ^([01][0-9]|2[0-3]):[0-5][0-9](,([01][0-9]|2[0-3]):[0-5][0-9]){0,5}$ ]] \
                || { echo "Use 24-hour times like 03:00 or 03:00,15:30 (up to 6)."; return 1; } ;;
        BACKUP_STACKS)
            IFS=',' read -ra stack_list <<< "$val"
            [ "${#stack_list[@]}" -gt 0 ] || { echo "Name at least one stack."; return 1; }
            for s in "${stack_list[@]}"; do
                [ -n "${STACK_NAMES[$s]:-}" ] || { echo "Unknown stack: $s"; return 1; }
            done ;;
        BACKUP_REMOTE)
            [[ "$val" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*@[A-Za-z0-9][A-Za-z0-9.-]*:/[A-Za-z0-9._/-]*$ ]] \
                || { echo "Use user@host:/absolute/path (letters, digits and . _ - / only)."; return 1; } ;;
        *) echo "Unknown backup setting: $key"; return 1 ;;
    esac
}

# Save <key>=<value> in .env (created with mode 600 when missing). An empty
# value removes the key, which brings the default back.
backup_set() {
    local key="$1" val="$2" msg
    if [ -z "$val" ]; then
        backup_unset "$key"
        return
    fi
    if ! msg=$(backup_validate "$key" "$val"); then
        echo "$msg" >&2
        return 1
    fi
    if [ ! -f "$AI_ENGINEERING_LAB_ENV_FILE" ]; then
        (umask 077; mkdir -p "$(dirname "$AI_ENGINEERING_LAB_ENV_FILE")" && : > "$AI_ENGINEERING_LAB_ENV_FILE") || return 1
    fi
    _write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" "$key" "$key=$val"
}

backup_unset() {
    [ -f "$AI_ENGINEERING_LAB_ENV_FILE" ] || return 0
    sed -i "/^${1}=/d" "$AI_ENGINEERING_LAB_ENV_FILE"
}

# One systemd OnCalendar= line per time of day, from BACKUP_DAYS and BACKUP_TIMES.
backup_oncalendar() {
    local days times prefix="" t
    local -a ts
    days=$(backup_setting BACKUP_DAYS)
    times=$(backup_setting BACKUP_TIMES)
    [ "$days" = daily ] || prefix="$days "
    IFS=',' read -ra ts <<< "$times"
    for t in "${ts[@]}"; do
        printf '%s*-*-* %s:00\n' "$prefix" "$t"
    done
}

# What the last backup run left behind: result, last_run, last_ok, remote, note.
backup_status_get() {
    [ -f "$AI_ENGINEERING_LAB_BACKUP_STATUS" ] || return 1
    local line
    line=$(grep -E "^${1}=" "$AI_ENGINEERING_LAB_BACKUP_STATUS" 2>/dev/null | tail -1) || return 1
    [ -n "$line" ] || return 1
    echo "${line#*=}"
}
backup_status_set() {
    _write_key_line "$AI_ENGINEERING_LAB_BACKUP_STATUS" "$1" "$1=$2"
}

backup_schedule_installed() {
    [ -f "$BACKUP_UNIT_DIR/$BACKUP_UNIT.timer" ]
}

# "5m", "3h", "2d" for a number of seconds.
backup_age_text() {
    local s="$1"
    if [ "$s" -lt 3600 ]; then echo "$((s / 60))m"
    elif [ "$s" -lt 86400 ]; then echo "$((s / 3600))h"
    else echo "$((s / 86400))d"; fi
}

# "ok|<text>" or "warn|<text>" for the menu header; nothing until a run is
# recorded. A failed last run, or none for 3 days (10 when the timer isn't
# daily), is a warning.
backup_last_summary() {
    local result last_ok now age limit=259200
    result=$(backup_status_get result) || return 0
    last_ok=$(backup_status_get last_ok) || last_ok=""
    now=$(date +%s)
    [ "$(backup_setting BACKUP_DAYS)" = daily ] || limit=864000
    if [ "$result" != ok ]; then
        echo "warn|last backup failed"
    elif [[ "$last_ok" =~ ^[0-9]+$ ]]; then
        age=$((now - last_ok))
        [ "$age" -ge 0 ] || age=0
        if [ "$age" -gt "$limit" ] && backup_schedule_installed; then
            echo "warn|last backup $(backup_age_text "$age") ago"
        else
            echo "ok|backup $(backup_age_text "$age") ago"
        fi
    fi
}

# Make <line> the line for <key> in a KEY=value file, creating the file if
# needed: it replaces every line starting "<key>=", or goes on a new line at
# the end. The text is stored literally. The file is swapped in whole, keeping
# its mode, so a failed write leaves the old one.
# Usage: _write_key_line <file> <key> <line>
_write_key_line() {
    local file="$1" key="$2" line="$3" tmp
    mkdir -p "$(dirname "$file")" || return 1
    touch "$file" || return 1
    file=$(readlink -f "$file") || return 1   # write through a symlink
    tmp=$(mktemp "$file.XXXXXX") || return 1
    # awk reads both strings from the environment, which leaves them as they are.
    if KEY_PREFIX="${key}=" NEW_LINE="$line" awk '
            index($0, ENVIRON["KEY_PREFIX"]) == 1 { print ENVIRON["NEW_LINE"]; found = 1; next }
            { print }
            END { if (!found) print ENVIRON["NEW_LINE"] }' "$file" > "$tmp" \
        && chmod --reference="$file" "$tmp" \
        && mv "$tmp" "$file"; then
        return 0
    fi
    rm -f "$tmp"
    return 1
}

# Set (or add) KEY="value" in .ai-engineering-lab.conf, creating the file if needed.
set_config_value() {
    _write_key_line "$AI_ENGINEERING_LAB_CONF" "$1" "$1=\"$2\""
}

# Remove KEY from .ai-engineering-lab.conf (no-op if absent).
unset_config_value() {
    [ -f "$AI_ENGINEERING_LAB_CONF" ] || return 0
    sed -i "/^${1}=/d" "$AI_ENGINEERING_LAB_CONF"
}

# Write the recorded runtime back to .ai-engineering-lab.conf. Call after any code that
# rewrites the whole file (setup-servers.sh, migrate.sh). Records nothing
# before setup has chosen a runtime.
save_runtime_config() {
    runtime_chosen || return 0
    set_config_value RUNTIME "$AI_ENGINEERING_LAB_RUNTIME"
    if [ -n "$_RECORDED_DOCKER_MODE" ]; then
        set_config_value DOCKER_MODE "$_RECORDED_DOCKER_MODE"
    fi
}

_saved_runtime() {
    local rt
    rt=$(get_config_value RUNTIME 2>/dev/null || true)
    case "$rt" in
        podman|docker) echo "$rt" ;;
    esac
}

# A Podman removal (uninstall-runtime.sh) deletes ~/.config/containers, where
# .env and .ai-engineering-lab.conf live. It copies them here first and puts them back
# right after; if it was killed in between, this puts back whatever is
# missing (never overwriting) before the runtime record is read. A stashed
# file that differs from the one in place moves to the backups folder, which
# the next removal doesn't empty.
AI_ENGINEERING_LAB_SETTINGS_STASH="${XDG_STATE_HOME:-$HOME/.local/state}/ai-engineering-lab/runtime-removal"
AI_ENGINEERING_LAB_SETTINGS_BACKUPS="${XDG_STATE_HOME:-$HOME/.local/state}/ai-engineering-lab/settings-backups"
# Returns 1, keeping the stash, when a file can't be restored or backed up.
restore_settings_stash() {
    [ -d "$AI_ENGINEERING_LAB_SETTINGS_STASH" ] || return 0
    local f stashed present copy
    mkdir -p "$AI_ENGINEERING_LAB_SETTINGS_DIR" || return 1
    for f in .env .ai-engineering-lab.conf; do
        stashed="$AI_ENGINEERING_LAB_SETTINGS_STASH/$f"
        present="$AI_ENGINEERING_LAB_SETTINGS_DIR/$f"
        [ -f "$stashed" ] || continue
        if [ ! -e "$present" ]; then
            cp -p "$stashed" "$present" || { rm -f "$present"; return 1; }
        elif ! cmp -s "$stashed" "$present"; then
            # They hold passwords: only this user may look.
            mkdir -p "$AI_ENGINEERING_LAB_SETTINGS_BACKUPS" \
                && chmod 700 "$AI_ENGINEERING_LAB_SETTINGS_BACKUPS" || return 1
            # Named without the leading dot, so a plain ls shows it.
            copy=$(mktemp "$AI_ENGINEERING_LAB_SETTINGS_BACKUPS/${f#.}.$(date +%Y%m%d-%H%M%S).XXXXXX") || return 1
            cp -p "$stashed" "$copy" || { rm -f "$copy"; return 1; }
        fi
    done
    rm -rf "$AI_ENGINEERING_LAB_SETTINGS_STASH"
}

# Name those backups, on every load until they're deleted.
report_settings_backups() {
    local f
    local -a copies=()
    for f in "$AI_ENGINEERING_LAB_SETTINGS_BACKUPS"/*; do
        if [ -f "$f" ]; then copies+=("$f"); fi
    done
    [ ${#copies[@]} -gt 0 ] || return 0
    {
        echo -e "${YELLOW}!${NC} Settings saved during a runtime removal differ from those in $AI_ENGINEERING_LAB_SETTINGS_DIR:"
        printf '    %s\n' "${copies[@]}"
        echo "  Copy back anything you need, then delete these copies to stop this message."
    } >&2
}
restore_settings_stash
report_settings_backups

# The recorded runtime and Docker mode. _RECORDED_DOCKER_MODE is the raw
# record (empty when Docker was never set up); DOCKER_MODE defaults to rootful.
_read_runtime_record() {
    AI_ENGINEERING_LAB_RUNTIME="$(_saved_runtime)"
    _RECORDED_DOCKER_MODE="$(get_config_value DOCKER_MODE 2>/dev/null || true)"
    case "$_RECORDED_DOCKER_MODE" in rootful|rootless) ;; *) _RECORDED_DOCKER_MODE="" ;; esac
    DOCKER_MODE="${_RECORDED_DOCKER_MODE:-rootful}"
}
_read_runtime_record

# Has setup chosen this project's (active) runtime?
runtime_chosen() { [ -n "$AI_ENGINEERING_LAB_RUNTIME" ]; }
is_docker() { [ "$AI_ENGINEERING_LAB_RUNTIME" = "docker" ]; }

# Did a removal of a runtime start but not pass verification?
# uninstall-runtime.sh sets the marker (to the runtime being removed) before
# changing anything and clears it only when verification passes.
# Usage: removal_pending_for podman|docker; runtime_removal_pending = the active one.
pending_removal_runtime() { get_state RUNTIME_REMOVAL_INCOMPLETE 2>/dev/null || true; }
removal_pending_for() { [ -n "$1" ] && [ "$(pending_removal_runtime)" = "$1" ]; }
runtime_removal_pending() { runtime_chosen && removal_pending_for "$AI_ENGINEERING_LAB_RUNTIME"; }

# Display name: runtime_name podman → Podman
runtime_name() { case "$1" in docker) echo "Docker" ;; podman) echo "Podman" ;; *) echo "${1^}" ;; esac; }

# The runtime that isn't the given one (default: the active one; empty
# before setup).
other_runtime() {
    case "${1:-$AI_ENGINEERING_LAB_RUNTIME}" in
        podman) echo docker ;;
        docker) echo podman ;;
    esac
}

# Version of an installed runtime (empty if it isn't installed). A `docker`
# command that is Podman's podman-docker shim doesn't count as Docker.
runtime_version() {
    local out
    command -v "$1" &>/dev/null || return 0
    out=$("$1" --version 2>/dev/null || true)
    case "$1" in
        podman) [[ "$out" == podman\ version* ]] && awk '{print $3}' <<< "$out" ;;
        docker) [[ "$out" == Docker\ version* ]] && awk '{print $3}' <<< "$out" | tr -d ',' ;;
    esac
    return 0
}
runtime_installed() { [ -n "$(runtime_version "$1")" ]; }

# Human-readable runtime name + version, e.g. "Docker 29.1.2 (rootless)".
# Empty before setup.
runtime_label() {
    runtime_chosen || return 0
    runtime_label_of "$AI_ENGINEERING_LAB_RUNTIME"
}

# The same for either runtime: runtime_label_of podman|docker
runtime_label_of() {
    local ver
    ver=$(runtime_version "$1")
    if [ "$1" = docker ]; then
        echo "Docker ${ver:-not installed}${ver:+ ($(recorded_docker_mode))}"
    else
        echo "Podman ${ver:-not installed}"
    fi
}

# How Docker is set up here: the record, else what the host shows.
recorded_docker_mode() {
    if [ -n "$_RECORDED_DOCKER_MODE" ]; then echo "$_RECORDED_DOCKER_MODE"; else detect_docker_mode; fi
}

# Every default image ref the repo uses, noted before pins
# are applied to STACK_IMAGES: only these can be pinned.
declare -A _AI_ENGINEERING_LAB_DEFAULT_IMAGES=()
for _csv in "${STACK_IMAGES[@]}"; do
    IFS=',' read -ra _refs <<< "$_csv"
    for _ref in "${_refs[@]}"; do _AI_ENGINEERING_LAB_DEFAULT_IMAGES[$_ref]=1; done
done
unset _csv _refs _ref
# DOCKER_HOST as this process found it, unless a parent AI-LAB script set it
# (it exports _AI_ENGINEERING_LAB_DOCKER_HOST alongside). Anything else is the user's or
# a profile's and can send docker commands to the wrong runtime.
AI_ENGINEERING_LAB_FOREIGN_DOCKER_HOST=""
if [ -n "${DOCKER_HOST:-}" ] && [ "$DOCKER_HOST" != "${_AI_ENGINEERING_LAB_DOCKER_HOST:-}" ]; then
    AI_ENGINEERING_LAB_FOREIGN_DOCKER_HOST="$DOCKER_HOST"
fi
_AI_ENGINEERING_LAB_DOCKER_HOST="${_AI_ENGINEERING_LAB_DOCKER_HOST:-}"

# Everything that depends on AI_ENGINEERING_LAB_RUNTIME / DOCKER_MODE. Runs when the
# library loads and again whenever the runtime acted on changes.
apply_runtime_settings() {
    _ENGINE_SUDO=""

    # Rootless Docker listens on a per-user socket and keeps its data under
    # the user's home; point the CLI at
    # them. Rootful Docker must not see these: compose falls back to the
    # system socket and data dir when they're unset.
    if is_docker && [ "$DOCKER_MODE" = "rootless" ]; then
        export AI_ENGINEERING_LAB_DOCKER_SOCK="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/docker.sock"
        export AI_ENGINEERING_LAB_DOCKER_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/docker"
        if [ -z "${DOCKER_HOST:-}" ]; then
            export _AI_ENGINEERING_LAB_DOCKER_HOST="unix://$AI_ENGINEERING_LAB_DOCKER_SOCK"
            export DOCKER_HOST="$_AI_ENGINEERING_LAB_DOCKER_HOST"
        fi
    else
        unset AI_ENGINEERING_LAB_DOCKER_SOCK AI_ENGINEERING_LAB_DOCKER_ROOT
        if [ -n "$_AI_ENGINEERING_LAB_DOCKER_HOST" ] && [ "${DOCKER_HOST:-}" = "$_AI_ENGINEERING_LAB_DOCKER_HOST" ]; then
            unset DOCKER_HOST
            _AI_ENGINEERING_LAB_DOCKER_HOST=""
        fi
    fi

    pin_stack_images
}

# ──────────────────────────────────────────────────────────────
# Image pins — versions upgrade.sh chose, stored outside the repo
# ──────────────────────────────────────────────────────────────
# The repo's quadlets, compose files and STACK_IMAGES hold the default image
# refs. A pin maps one default ref to the version upgrade.sh chose on this
# server; it's applied to STACK_IMAGES when the library loads and to every
# definition file as it's deployed. When the repo's default moves on (a newer
# tag is committed), the old pin is stale: it matches no default, so it's
# ignored everywhere.

# Is this a ref the repo uses by default?
is_default_image() {
    [ -n "$1" ] && [ -n "${_AI_ENGINEERING_LAB_DEFAULT_IMAGES[$1]:-}" ]
}

# The ref to use for a repo default ref (the pinned one, or the ref itself).
# Any other ref is returned as it is.
pinned_image() {
    local ref="$1" pinned=""
    if is_default_image "$ref" && [ -f "$AI_ENGINEERING_LAB_IMAGE_PINS" ]; then
        pinned=$(awk -v r="$ref" '$1 == r { p = $2 } END { print p }' "$AI_ENGINEERING_LAB_IMAGE_PINS")
    fi
    echo "${pinned:-$ref}"
}

# The repo default whose pin chose this ref (else the ref itself). Stale pins
# don't count.
pin_default_of() {
    local ref="$1" def=""
    if [ -f "$AI_ENGINEERING_LAB_IMAGE_PINS" ]; then
        while read -r def _ || [ -n "$def" ]; do
            if is_default_image "$def" && [ "$(pinned_image "$def")" = "$ref" ]; then
                echo "$def"
                return 0
            fi
        done < "$AI_ENGINEERING_LAB_IMAGE_PINS"
    fi
    echo "$ref"
}

# Record (or, when chosen = default, drop) the pin for a repo default ref.
# Written to a temp file and moved into place, so it's never half-written.
set_image_pin() {
    local def="$1" chosen="$2" tmp
    mkdir -p "$(dirname "$AI_ENGINEERING_LAB_IMAGE_PINS")"
    tmp=$(mktemp "${AI_ENGINEERING_LAB_IMAGE_PINS}.XXXXXX")
    if [ -f "$AI_ENGINEERING_LAB_IMAGE_PINS" ]; then
        awk -v r="$def" '$1 != r' "$AI_ENGINEERING_LAB_IMAGE_PINS" > "$tmp"
    fi
    [ "$chosen" != "$def" ] && echo "$def $chosen" >> "$tmp"
    mv "$tmp" "$AI_ENGINEERING_LAB_IMAGE_PINS"
}

# Map every STACK_IMAGES entry through its pin. Idempotent.
pin_stack_images() {
    [ -f "$AI_ENGINEERING_LAB_IMAGE_PINS" ] || return 0
    local stack img out
    local -a imgs
    for stack in "${!STACK_IMAGES[@]}"; do
        IFS=',' read -ra imgs <<< "${STACK_IMAGES[$stack]}"
        out=""
        for img in "${imgs[@]}"; do out+="${out:+,}$(pinned_image "$img")"; done
        STACK_IMAGES[$stack]="$out"
    done
}

# Swap one ref for another in STACK_IMAGES (every stack that uses it).
swap_stack_image() {
    local old="$1" new="$2" stack img out
    local -a imgs
    for stack in "${!STACK_IMAGES[@]}"; do
        IFS=',' read -ra imgs <<< "${STACK_IMAGES[$stack]}"
        out=""
        for img in "${imgs[@]}"; do
            [ "$img" = "$old" ] && img="$new"
            out+="${out:+,}$img"
        done
        STACK_IMAGES[$stack]="$out"
    done
}

# Replace one image ref with another in the given files. Matches the whole
# ref only (so "postgres:17" never rewrites "postgres:17.6").
# Usage: replace_image_ref <old> <new> <file>...
replace_image_ref() {
    local old="$1" new="$2" f re
    shift 2
    # Image refs never contain "#", so it's the sed delimiter.
    re=$(printf '%s' "$old" | sed 's/[][\.*^$|+?(){}]/\\&/g')
    for f in "$@"; do
        grep -qF "$old" "$f" 2>/dev/null || continue
        sed -i -E "s#${re}([^A-Za-z0-9_.-]|\$)#${new}\1#g" "$f"
    done
}

# Apply every pin to freshly deployed definition files.
# Usage: apply_image_pins <file>...
apply_image_pins() {
    [ -f "$AI_ENGINEERING_LAB_IMAGE_PINS" ] || return 0
    local def="" chosen
    # The last line counts without a newline too, as it does for pinned_image.
    while read -r def _ || [ -n "$def" ]; do
        chosen=$(pinned_image "$def")
        if [ "$chosen" != "$def" ]; then
            replace_image_ref "$def" "$chosen" "$@"
        fi
    done < "$AI_ENGINEERING_LAB_IMAGE_PINS"
}

# The deployed definition files of the lab's stacks on the active runtime, one
# per line: their .container quadlets, or the YAML in their compose folders.
# Anything else there is the user's. Parked stacks and the other runtime's
# definitions aren't listed: they're deployed afresh, with the pins, when a
# switch installs them again.
deployed_stack_files() {
    local stack f qdir="${QUADLET_DIR:-$HOME/.config/containers/systemd}"
    local -a files
    for stack in "${STACK_ORDER[@]}"; do
        if is_docker; then
            for f in "$COMPOSE_DEPLOY_DIR/$stack/"*.yaml; do
                if [ -f "$f" ]; then echo "$f"; fi
            done
        else
            IFS=',' read -ra files <<< "${STACK_QUADLETS[$stack]}"
            for f in "${files[@]}"; do
                if [[ "$f" == *.container ]] && [ -f "$qdir/$f" ]; then echo "$qdir/$f"; fi
            done
        fi
    done
}

# ──────────────────────────────────────────────────────────────
# Database versions upgrade.sh leaves alone
# ──────────────────────────────────────────────────────────────
# PostgreSQL: a data directory only works with the major version that created
# it, and from 18 the official image won't start with the volume where this
# stack mounts it. MongoDB: it only moves one major version at a time, after
# setFeatureCompatibilityVersion, so a jump leaves a volume that won't start.
# upgrade.sh keeps both on the repo's ref (minor releases arrive through
# update.sh).

# Is this an image upgrade.sh must not move to another version?
image_held() {
    case "${1%:*}" in
        docker.io/pgvector/pgvector | docker.io/library/postgres | docker.io/library/mongo) return 0 ;;
    esac
    return 1
}

apply_runtime_settings

# Stop setup-docker.sh from changing the mode of a Docker that's already set
# up (rootful ↔ rootless is a reinstall). Usage: refuse_docker_mode_change <mode>
refuse_docker_mode_change() {
    local mode="$1"
    [ -n "$mode" ] && [ -n "$_RECORDED_DOCKER_MODE" ] && [ "$mode" != "$_RECORDED_DOCKER_MODE" ] || return 0
    runtime_installed docker || return 0
    ui_error "Docker is set up here as ${_RECORDED_DOCKER_MODE}; changing it to ${mode} means reinstalling it."
    echo "    Remove Docker first (./ai-engineering-lab.sh → Container runtime → Remove runtime), then install it again."
    exit 1
}

# Record a runtime a setup script just installed. The first one becomes the
# active runtime; a second one is only installed — switch-runtime.sh makes it
# active. Docker's mode is recorded either way.
# Usage: record_runtime_setup podman|docker [rootful|rootless]
record_runtime_setup() {
    if [ "$1" = docker ]; then
        _RECORDED_DOCKER_MODE="${2:-$DOCKER_MODE}"
        set_config_value DOCKER_MODE "$_RECORDED_DOCKER_MODE"
        if is_docker || ! runtime_chosen; then DOCKER_MODE="$_RECORDED_DOCKER_MODE"; fi
    fi
    if ! runtime_chosen; then
        AI_ENGINEERING_LAB_RUNTIME="$1"
        set_config_value RUNTIME "$1"
    fi
    apply_runtime_settings
}

# Make an installed runtime the active one (switch-runtime.sh, and the menu
# after the active runtime was removed). Writes the record.
# Usage: set_active_runtime podman|docker
set_active_runtime() {
    case "$1" in podman|docker) ;; *) return 1 ;; esac
    set_config_value RUNTIME "$1"
    if [ "$1" = docker ] && [ -z "$_RECORDED_DOCKER_MODE" ]; then
        _RECORDED_DOCKER_MODE=$(detect_docker_mode)
        set_config_value DOCKER_MODE "$_RECORDED_DOCKER_MODE"
    fi
    reload_runtime_config
}

# Act as the given runtime in this process only — the helpers (engine,
# service_state, stage_stack, ...) then target it. Never writes the record.
# Usage: act_as_runtime podman|docker
act_as_runtime() {
    AI_ENGINEERING_LAB_RUNTIME="$1"
    if [ "$1" = docker ]; then DOCKER_MODE=$(recorded_docker_mode); fi
    apply_runtime_settings
}

# Re-read the recorded runtime, e.g. after a setup script (a child process)
# recorded it. Reads the record; never picks a runtime itself.
reload_runtime_config() {
    _read_runtime_record
    apply_runtime_settings
}

# runtime_status for either runtime (run in a subshell; changes nothing here).
runtime_status_of() { ( act_as_runtime "$1"; runtime_status ); }

# Which runtimes a stack works on (default: both, STACK_RUNTIMES): a stack
# that only works on one blocks switching away from it while it's installed.
stack_supports() {  # stack_supports <stack> podman|docker
    [[ ",${STACK_RUNTIMES[$1]:-podman,docker}," == *",$2,"* ]]
}

# Is a runtime switch under way (or interrupted)? The marker holds
# "<from> <to> <stack>..." and is cleared when the switch finishes or is
# rolled back (switch-runtime.sh).
switch_pending() { [ -n "$(get_state RUNTIME_SWITCH_IN_PROGRESS 2>/dev/null || true)" ]; }

# Stacks kept stopped on an inactive runtime. Podman: the quadlets are moved
# here (so systemd neither starts them at boot nor shows them), containers go
# with their units, volumes stay. Docker: `compose stop` (containers and
# volumes stay; unless-stopped keeps them down after a reboot).
AI_ENGINEERING_LAB_PARKED_DIR="${AI_ENGINEERING_LAB_PARKED_DIR:-$HOME/.config/ai-engineering-lab/parked}"

# Stop a stack on the runtime acted as, keeping its containers' data.
# Usage: park_stack <stack>
park_stack() {
    local stack="$1" svc f qdir="${QUADLET_DIR:-$HOME/.config/containers/systemd}"
    local -a svcs files
    if is_docker; then
        [ -d "$COMPOSE_DEPLOY_DIR/$stack" ] || return 0
        compose_cmd "$stack" stop
    else
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do systemctl --user stop "$svc" 2>/dev/null || true; done
        IFS=',' read -ra files <<< "${STACK_QUADLETS[$stack]}"
        mkdir -p "$AI_ENGINEERING_LAB_PARKED_DIR/podman/$stack"
        for f in "${files[@]}"; do
            [[ "$f" == *.volume ]] && systemctl --user stop "${f%.volume}-volume.service" 2>/dev/null || true
            [ -f "$qdir/$f" ] && mv -f "$qdir/$f" "$AI_ENGINEERING_LAB_PARKED_DIR/podman/$stack/"
        done
        systemctl --user daemon-reload
    fi
}

# Is a stack kept stopped (parked) on the runtime acted as?
stack_parked() {
    if is_docker; then
        [ -d "$COMPOSE_DEPLOY_DIR/$1" ]
    else
        [ -n "$(ls -A "$AI_ENGINEERING_LAB_PARKED_DIR/podman/$1" 2>/dev/null)" ]
    fi
}

# Bring a parked stack back and start it on the runtime acted as.
# Usage: unpark_stack <stack>
unpark_stack() {
    local stack="$1" qdir="${QUADLET_DIR:-$HOME/.config/containers/systemd}"
    if ! is_docker && [ -d "$AI_ENGINEERING_LAB_PARKED_DIR/podman/$stack" ]; then
        mkdir -p "$qdir"
        find "$AI_ENGINEERING_LAB_PARKED_DIR/podman/$stack" -maxdepth 1 -type f -exec mv -f {} "$qdir/" \;
        rmdir "$AI_ENGINEERING_LAB_PARKED_DIR/podman/$stack" 2>/dev/null || true
    fi
    start_stack "$stack"
}

# Forget a parked copy that a fresh deploy has replaced.
drop_parked_stack() { rm -rf "${AI_ENGINEERING_LAB_PARKED_DIR:?}/podman/$1"; }

# Docker's mode as set up on this host: rootless if a per-user daemon is
# set up, else rootful. Used by setup and uninstall, not to pick a runtime.
detect_docker_mode() {
    if [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/docker.sock" ] \
        || systemctl --user is-enabled docker &>/dev/null; then
        echo "rootless"
    else
        echo "rootful"
    fi
}

# Can the recorded runtime be queried right now? Cheap checks only (no daemon
# round trip), so the menu header can call it on every redraw. Prints one of:
#   ok | not-chosen | missing | daemon-down | needs-sudo | no-user-systemd
# missing = recorded but not installed (e.g. Podman recorded, only Docker here).
runtime_status() {
    runtime_chosen || { echo "not-chosen"; return; }
    runtime_installed "$AI_ENGINEERING_LAB_RUNTIME" || { echo "missing"; return; }
    if is_docker; then
        if [ "$DOCKER_MODE" = "rootless" ]; then
            [ -S "${AI_ENGINEERING_LAB_DOCKER_SOCK:-}" ] || { echo "daemon-down"; return; }
        else
            [ -S /var/run/docker.sock ] || { echo "daemon-down"; return; }
            [ -w /var/run/docker.sock ] || { echo "needs-sudo"; return; }
        fi
    fi
    # Podman services, and the rootless Docker daemon, are user units.
    if ! is_docker || [ "$DOCKER_MODE" = "rootless" ]; then
        systemctl --user show-environment &>/dev/null || { echo "no-user-systemd"; return; }
    fi
    echo "ok"
}

# One-line problem + fix for the not-chosen / missing states (empty otherwise).
# Prints two lines: the problem, then how to fix it.
runtime_problem() {
    local name other
    if ! runtime_chosen; then
        echo "No container runtime is set up for this project yet."
        echo "Set one up: ./ai-engineering-lab.sh → Container runtime → Set up runtime (or ./scripts/setup-podman.sh / setup-docker.sh)."
        return
    fi
    runtime_installed "$AI_ENGINEERING_LAB_RUNTIME" && return 0
    name=$(runtime_name "$AI_ENGINEERING_LAB_RUNTIME")
    other=$(other_runtime)
    if runtime_installed "$other"; then
        echo "${name} is the active runtime (RUNTIME=${AI_ENGINEERING_LAB_RUNTIME}), but only $(runtime_name "$other") is installed."
    else
        echo "${name} is the active runtime (RUNTIME=${AI_ENGINEERING_LAB_RUNTIME}), but it isn't installed."
    fi
    if runtime_removal_pending; then
        echo "Removing ${name} didn't finish. Finish it: ./ai-engineering-lab.sh → Container runtime → Remove runtime (or ./scripts/uninstall-runtime.sh --runtime ${AI_ENGINEERING_LAB_RUNTIME})."
        return
    fi
    if runtime_installed "$other"; then
        echo "Reinstall it (./scripts/setup-${AI_ENGINEERING_LAB_RUNTIME}.sh) or make $(runtime_name "$other") active: ./scripts/switch-runtime.sh --activate ${other}"
    else
        echo "Reinstall it: ./scripts/setup-${AI_ENGINEERING_LAB_RUNTIME}.sh — or ./scripts/uninstall-runtime.sh clears the record so setup can pick again."
    fi
}

# Exit unless the recorded runtime is set up and installed. For scripts that
# install or change stacks. Usage: require_runtime
require_runtime() {
    local problem
    problem=$(runtime_problem)
    [ -z "$problem" ] && return 0
    ui_error "$(head -1 <<< "$problem")"
    echo "    $(tail -1 <<< "$problem")"
    exit 1
}

# For maintenance scripts: before setup there can be no stacks, so say so and
# exit cleanly; a recorded runtime that's missing is an error.
# Usage: exit_if_no_runtime "back up"
exit_if_no_runtime() {
    if ! runtime_chosen && ! runtime_installed podman && ! runtime_installed docker; then
        ui_warning "No container runtime is set up, so no stacks are installed — nothing to $1."
        echo "    Set one up first: ./ai-engineering-lab.sh → Container runtime → Set up runtime."
        exit 0
    fi
    require_runtime
}

# Why the active runtime can't be queried: nothing when it answers, else the
# same two lines as runtime_problem. Unlike runtime_status it asks the runtime
# itself, so a stale socket or a broken install is caught, and rootful Docker
# without the docker group is asked through sudo (which may want a password).
runtime_query_problem() {
    local st name why
    st=$(runtime_status)
    case "$st" in
        not-chosen|missing) runtime_problem; return ;;
    esac
    name=$(runtime_name "$AI_ENGINEERING_LAB_RUNTIME")
    why="so what it holds can't be listed or removed."
    case "$st" in
        daemon-down)
            echo "The ${name} daemon isn't running, ${why}"
            echo "Start it: $(runtime_wake_hint "$AI_ENGINEERING_LAB_RUNTIME")" ;;
        no-user-systemd)
            echo "There's no systemd user session for ${name}, ${why}"
            echo "Log in as ${USER:-$(id -un)} directly (SSH or console), not via su or sudo." ;;
        needs-sudo)
            echo "  Checking ${name} (needs sudo)..." >&2
            engine ps -q >/dev/null 2>&1 && return 0
            echo "${name} didn't answer through sudo, ${why}"
            echo "Check that 'sudo docker ps' works, or log in again so your docker group membership applies." ;;
        *)
            engine ps -q >/dev/null 2>&1 && return 0
            echo "${name} isn't answering, ${why}"
            echo "See why: ${AI_ENGINEERING_LAB_RUNTIME} ps" ;;
    esac
}

# Exit unless the active runtime answers. For scripts that remove or back up
# things, where an unanswered query would read as "nothing there".
require_reachable_runtime() {
    local problem
    problem=$(runtime_query_problem)
    [ -z "$problem" ] && return 0
    ui_error "$(head -1 <<< "$problem")"
    echo "    $(tail -1 <<< "$problem")"
    exit 1
}

# Run the active container CLI: `engine ps`, `engine volume inspect x`, ...
# Rootful Docker falls back to sudo until the user's docker group membership
# takes effect (next login).
_ENGINE_SUDO=""
engine() {
    if is_docker; then
        if [ -z "$_ENGINE_SUDO" ]; then
            _ENGINE_SUDO=false
            if [ "$DOCKER_MODE" != "rootless" ] && [ -S /var/run/docker.sock ] && [ ! -w /var/run/docker.sock ]; then
                _ENGINE_SUDO=true
            fi
        fi
        if [ "$_ENGINE_SUDO" = true ]; then
            sudo docker "$@"
        else
            docker "$@"
        fi
    else
        podman "$@"
    fi
}

# Directory a stack's config files (garage.toml, ...) go in.
stack_config_dir() {
    if is_docker; then
        echo "$COMPOSE_DEPLOY_DIR/$1"
    else
        echo "$AI_ENGINEERING_LAB_SETTINGS_DIR"
    fi
}

# Container name behind a service: ailab-postgres.service -> ailab-postgres
svc_container() { echo "${1%.service}"; }

# State of one service: running | stopped | not-installed
service_state() {
    local svc="$1"
    if is_docker; then
        local st
        st=$(engine container inspect -f '{{.State.Status}}' "$(svc_container "$svc")" 2>/dev/null) || { echo "not-installed"; return; }
        [ "$st" = "running" ] && echo "running" || echo "stopped"
    else
        if systemctl --user is-active "$svc" &>/dev/null; then
            echo "running"
        elif systemctl --user is-enabled "$svc" &>/dev/null; then
            echo "stopped"
        else
            echo "not-installed"
        fi
    fi
}

# Start / stop / restart one service.
# Usage: service_ctl start|stop|restart <svc>
service_ctl() {
    local action="$1" svc="$2"
    if is_docker; then
        engine "$action" "$(svc_container "$svc")" >/dev/null
    else
        systemctl --user "$action" "$svc"
    fi
}

# Health of a running container: healthy | unhealthy | none
container_health() {
    local name="$1"
    if is_docker; then
        local h
        h=$(engine inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{end}}' "$name" 2>/dev/null || true)
        case "$h" in
            healthy) echo "healthy" ;;
            "") echo "none" ;;
            *) echo "unhealthy" ;;
        esac
    else
        if engine healthcheck run "$name" &>/dev/null; then
            echo "healthy"
        else
            echo "unhealthy"
        fi
    fi
}

# -f flags for a deployed compose project (compose.yaml plus any override
# files recorded in its .compose-files).
_compose_file_args() {
    local dir="$COMPOSE_DEPLOY_DIR/$1"
    local f
    if [ -f "$dir/.compose-files" ]; then
        while IFS= read -r f; do
            [ -n "$f" ] && printf -- '-f\n%s\n' "$dir/$f"
        done < "$dir/.compose-files"
    else
        printf -- '-f\n%s\n' "$dir/compose.yaml"
    fi
}

# Docker: compose expects the shared network to exist.
ensure_shared_network() {
    is_docker || return 0
    engine network inspect "$AI_ENGINEERING_LAB_NETWORK" &>/dev/null && return 0
    engine network create "$AI_ENGINEERING_LAB_NETWORK" >/dev/null
}

# Remove the shared network and its quadlet. Fails if the network stays.
remove_shared_network() {
    local qdir="${QUADLET_DIR:-$AI_ENGINEERING_LAB_SETTINGS_DIR}" left=0
    is_docker || systemctl --user stop "$AI_ENGINEERING_LAB_NETWORK-network.service" 2>/dev/null || true
    if engine network inspect "$AI_ENGINEERING_LAB_NETWORK" &>/dev/null; then
        engine network rm "$AI_ENGINEERING_LAB_NETWORK" &>/dev/null || left=1
    fi
    is_docker || rm -f "${qdir:?}/$AI_ENGINEERING_LAB_NETWORK.network"
    return "$left"
}

# Where a container on this server reaches another service, as host:port.
# Usage: lab_endpoint <stack> <container> <container port> <published port>
# Another server: its address. Here: the container's name on the shared
# network, or the host's published port while the container predates that
# network.
lab_endpoint() {
    local stack="$1" ctr="$2" port="$3" published="$4" host nets
    load_config 2>/dev/null || true
    if ! is_local_stack "$stack"; then
        host=$(get_stack_host "$stack")
        case "$host" in
            localhost | 127.0.0.1) ;;
            *) echo "$host:$published"; return 0 ;;
        esac
    fi
    # shellcheck disable=SC2016  # a Go template, expanded by the runtime
    if nets=$(engine container inspect "$ctr" --format '{{range $name, $_ := .NetworkSettings.Networks}}{{$name}} {{end}}' 2>/dev/null) \
        && [[ " $nets " != *" $AI_ENGINEERING_LAB_NETWORK "* ]]; then
        echo "host.containers.internal:$published"
    else
        echo "$ctr:$port"
    fi
}

# docker compose for a deployed stack: compose_cmd <stack> up -d ...
compose_cmd() {
    local stack="$1"; shift
    # up and create both resolve the external network, so both need it to exist.
    case "${1:-}" in up | create) ensure_shared_network || return 1 ;; esac
    local -a fargs
    mapfile -t fargs < <(_compose_file_args "$stack")
    engine compose -p "$stack" --project-directory "$COMPOSE_DEPLOY_DIR/$stack" "${fargs[@]}" "$@"
}

# Copy a stack's definition files into place without starting anything,
# with this server's image pins applied.
#   Podman: quadlets -> ~/.config/containers/systemd/
#   Docker: compose/<stack>/*.yaml -> ~/.config/ai-engineering-lab/compose/<stack>/
# Needs PROJECT_DIR (and QUADLET_DIR for Podman) set by the caller.
stage_stack() {
    local stack="$1"
    check_publish_address || return 1
    if is_docker; then
        local dir="$COMPOSE_DEPLOY_DIR/$stack"
        mkdir -p "$dir"
        cp "$PROJECT_DIR/compose/$stack/"*.yaml "$dir/"
        apply_image_pins "$dir/"*.yaml
        apply_publish_address "$dir/"*.yaml || return 1
        # Compose reads .env in the project dir for ${VAR} interpolation, and
        # the compose files use it as env_file too.
        ln -sfn "$AI_ENGINEERING_LAB_ENV_FILE" "$dir/.env"
        [ -f "$dir/.compose-files" ] || echo "compose.yaml" > "$dir/.compose-files"
    else
        mkdir -p "$QUADLET_DIR"
        copy_stack_quadlets "$stack"
    fi
}

# ── Locally built images ──

# Build a STACK_BUILD stack's image from images/<stack>/. Layers are cached, so
# a rebuild with nothing changed is quick. --pull also refreshes the base image.
# Needs PROJECT_DIR. Usage: build_stack_image <stack> [--pull]
build_stack_image() {
    local stack="$1" base
    [ "${STACK_BUILD[$stack]:-pull}" = build ] || return 0
    base="${STACK_BASE_IMAGE[$stack]}"
    if [ -n "${STACK_BASE_IMAGE_GPU[$stack]:-}" ] && gpu_ready; then
        base="${STACK_BASE_IMAGE_GPU[$stack]}"
    fi
    echo "Building ${STACK_IMAGES[$stack]} (the first build takes a few minutes)..."
    # shellcheck disable=SC2086  # $2 is empty or one flag
    engine build ${2:-} --build-arg "BASE=$base" -t "${STACK_IMAGES[$stack]}" \
        -f "$PROJECT_DIR/images/$stack/Dockerfile" \
        "$PROJECT_DIR/${STACK_BUILD_CONTEXT[$stack]:-images/$stack}"
}

# Build the image only if it isn't there, so a stack can be started on a
# runtime that never built it.
ensure_stack_image() {
    [ "${STACK_BUILD[$1]:-pull}" = build ] || return 0
    engine image inspect "${STACK_IMAGES[$1]}" &>/dev/null || build_stack_image "$1"
}

# ── Install-script helpers: .env keys, waiting, GPU, files in volumes ──

# Is KEY set to a non-empty value in .env?
env_has() { [ -n "$(get_env_value "$1" 2>/dev/null || true)" ]; }

# Add KEY=value to .env when KEY isn't set. Never changes a value that is set,
# so a re-install keeps the user's choices and older servers pick up new keys.
ensure_env_value() {
    local key="$1" value="$2" fresh=false
    env_has "$key" && return 0
    [ -f "$AI_ENGINEERING_LAB_ENV_FILE" ] || fresh=true
    if ! _write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" "$key" "$key=$value"; then
        ui_error "Couldn't write $key to $AI_ENGINEERING_LAB_ENV_FILE"
        return 1
    fi
    [ "$fresh" = false ] || chmod 600 "$AI_ENGINEERING_LAB_ENV_FILE" 2>/dev/null || true
    echo "  Added $key to .env"
}

# A random hex string of <bytes> random bytes (default 24).
random_secret() {
    od -An -N"${1:-24}" -tx1 /dev/urandom | tr -d ' \n'
    echo
}

# Add KEY to .env with a generated secret when it isn't set.
ensure_env_secret() { env_has "$1" || ensure_env_value "$1" "$(random_secret "${2:-24}")"; }

# Wait until a container's health check passes: wait_for_container <name> [seconds].
wait_for_container() {
    local name="$1" max="${2:-120}" waited=0
    while [ "$waited" -lt "$max" ]; do
        [ "$(container_health "$name")" = "healthy" ] && return 0
        sleep 3
        waited=$((waited + 3))
    done
    return 1
}

# An NVIDIA GPU the driver can see.
gpu_present() { command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; }

# A GPU the active runtime can hand to a container: Docker needs the nvidia
# runtime, Podman a CDI spec (from the NVIDIA Container Toolkit).
gpu_ready() {
    local out
    gpu_present || return 1
    if is_docker; then
        # Capture first: grep -q exits at the first match and would leave a
        # long `engine info` to die of SIGPIPE, which pipefail reports as failure.
        out=$(engine info --format '{{json .Runtimes}}' 2>/dev/null) || out=""
        [[ "$out" == *nvidia* ]]
    else
        [ -f /etc/cdi/nvidia.yaml ] || [ -f /var/run/cdi/nvidia.yaml ]
    fi
}

# How to make a present GPU usable, for a hint.
gpu_setup_hint() {
    if is_docker; then
        echo "Install nvidia-container-toolkit, then: sudo nvidia-ctk runtime configure --runtime=docker && sudo systemctl restart docker"
    else
        echo "Install nvidia-container-toolkit, then: sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml"
    fi
}

# Give a stack's container the GPU: gpu_apply <stack> <service> on|off. Podman
# gets AddDevice=nvidia.com/gpu=all in the deployed quadlet (call after
# stage_stack, which writes it without); Docker lists compose.gpu.yaml in
# .compose-files.
gpu_apply() {
    local stack="$1" svc="$2" state="$3"
    if is_docker; then
        local dir="$COMPOSE_DEPLOY_DIR/$stack"
        { echo "compose.yaml"; [ "$state" != on ] || echo "compose.gpu.yaml"; } > "$dir/.compose-files"
    elif [ "$state" = on ]; then
        local f="$QUADLET_DIR/$svc.container"
        grep -q '^AddDevice=nvidia.com/gpu=all' "$f" || sed -i '/^\[Container\]/a AddDevice=nvidia.com/gpu=all' "$f"
    fi
}

# Write stdin to a file inside a volume with a throwaway helper container:
# volume_write_file <volume> <path in volume> [--if-missing]. With
# --if-missing an existing file is left alone (the input is discarded).
volume_write_file() {
    local vol="$1" path="$2" mode="${3:-}"
    # The script is for the container's sh, so $1/$2 must stay unexpanded here.
    # shellcheck disable=SC2016
    engine run --rm -i -v "$vol:/v:Z" "$HELPER_IMAGE" sh -c '
        f="/v/$1"
        mkdir -p "$(dirname "$f")"
        if [ "$2" = "--if-missing" ] && [ -e "$f" ]; then cat > /dev/null; else cat > "$f"; fi
    ' sh "$path" "$mode"
}

# Run SQL as the superuser in the PostgreSQL container: pg_exec <db> <sql>.
pg_exec() {
    local db="$1" sql="$2" user
    user=$(get_env_value POSTGRES_USER 2>/dev/null || true)
    engine exec -i ailab-postgres psql -v ON_ERROR_STOP=1 -U "${user:-postgres}" -d "$db" -tAq -c "$sql"
}

# A database and a role of the same name in the PostgreSQL container, the role
# owning the database: ensure_pg_database <name> <password .env key>. Creates
# what is missing; an existing role gets the password from .env again.
ensure_pg_database() {
    local name="$1" key="$2" pass found
    if ! [[ "$name" =~ ^[a-z_][a-z0-9_]*$ ]]; then
        ui_error "ensure_pg_database: '$name' isn't a valid database name"
        return 1
    fi
    pass=$(get_env_value "$key" 2>/dev/null || true)
    if [ -z "$pass" ]; then
        ui_error "ensure_pg_database: $key isn't set in .env"
        return 1
    fi
    pass=${pass//\'/\'\'}
    found=$(pg_exec postgres "SELECT 1 FROM pg_roles WHERE rolname='$name'") || return 1
    if [ "$found" = 1 ]; then
        pg_exec postgres "ALTER ROLE $name WITH LOGIN PASSWORD '$pass'" >/dev/null || return 1
    else
        pg_exec postgres "CREATE ROLE $name WITH LOGIN PASSWORD '$pass'" >/dev/null || return 1
    fi
    found=$(pg_exec postgres "SELECT 1 FROM pg_database WHERE datname='$name'") || return 1
    [ "$found" = 1 ] || pg_exec postgres "CREATE DATABASE $name OWNER $name" >/dev/null
}

# Start (or recreate after a change) every service in a staged stack.
start_stack() {
    local stack="$1"
    ensure_stack_image "$stack" || return 1
    if is_docker; then
        compose_cmd "$stack" up -d --remove-orphans
    else
        systemctl --user daemon-reload
        local svc
        local -a svcs
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do
            echo "  Starting $svc..."
            systemctl --user start "$svc"
        done
    fi
}

# Apply new definitions/images to a running stack: Podman reloads systemd and
# restarts active services; Docker recreates changed containers.
apply_stack() {
    local stack="$1"
    ensure_stack_image "$stack" || return 1
    if is_docker; then
        compose_cmd "$stack" up -d --remove-orphans
    else
        systemctl --user daemon-reload
        local svc
        local -a svcs
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do
            if systemctl --user is-active "$svc" &>/dev/null; then
                echo "  Restarting $svc..."
                systemctl --user restart "$svc"
            fi
        done
    fi
}

# Make sure a staged stack's named volumes exist before seeding them.
# Docker: `compose create` makes them (labelled as the project's own) without
# starting anything. Podman: create each STACK_VOLUMES entry directly.
ensure_stack_volumes() {
    local stack="$1"
    if is_docker; then
        compose_cmd "$stack" create --quiet-pull >/dev/null
    else
        systemctl --user daemon-reload
        local vol
        local -a vols
        IFS=',' read -ra vols <<< "${STACK_VOLUMES[$stack]}"
        for vol in "${vols[@]}"; do
            engine volume inspect "$vol" &>/dev/null || engine volume create "$vol" >/dev/null
        done
    fi
}

# The images a stack's quadlets run, each with its service, read from the
# repo's .container files: one "<image> <name>.service" per line. These are
# the repo default refs; map them through pinned_image before pulling.
# Needs PROJECT_DIR set by the caller.
stack_image_services() {
    local stack="$1" f img
    local -a files
    IFS=',' read -ra files <<< "${STACK_QUADLETS[$stack]:-}"
    for f in "${files[@]}"; do
        [[ "$f" == *.container ]] || continue
        img=$(_quadlet_value "$PROJECT_DIR/quadlets/$stack/$f" Image)
        [ -n "$img" ] && echo "$img ${f%.container}.service"
    done
    return 0
}

# Copy a stack's STACK_CONFIG_FILES from configs/<stack>/ into its config dir
# (stack_config_dir). Under Docker a "<name>.docker.<ext>" file, when there is
# one, is copied as "<name>.<ext>" instead. Needs PROJECT_DIR set by the caller.
copy_stack_config_files() {
    local stack="$1" f src docker_src dir
    local -a files
    dir="$(stack_config_dir "$stack")"
    IFS=',' read -ra files <<< "${STACK_CONFIG_FILES[$stack]:-}"
    for f in "${files[@]}"; do
        src="$PROJECT_DIR/configs/$stack/$f"
        docker_src="$PROJECT_DIR/configs/$stack/${f%.*}.docker.${f##*.}"
        if is_docker && [ -f "$docker_src" ]; then
            src="$docker_src"
        fi
        cp "$src" "$dir/$f"
    done
    # Files made from this server's setup, not shipped: rewritten here so an
    # update (which copies the shipped ones again) never leaves the empty ones.
    case "$stack" in
        monitoring) write_monitoring_targets "$dir" ;;
        postgres) write_pgadmin_servers "$dir" ;;
        llm)
            write_litellm_callbacks "$dir/litellm-config.yaml"
            # A stack that adds a model to LiteLLM (vllm) defines
            # register_<stack>_in_litellm <deployed config>.
            local s fn
            for s in "${STACK_ORDER[@]}"; do
                fn="register_${s//-/_}_in_litellm"
                if declare -F "$fn" >/dev/null; then "$fn" "$dir/litellm-config.yaml"; fi
            done
            ;;
    esac
    # write_<stack>_env, for a stack that has one (langfuse, pipelines, and
    # any stack file's).
    local writer="write_${stack//-/_}_env"
    if declare -F "$writer" >/dev/null; then "$writer" "$dir"; fi
    return 0
}

# ── Langfuse ──────────────────────────────────────────────────
# pgAdmin replaced CloudBeaver: on a server installed earlier, add pgAdmin's
# settings and remove CloudBeaver. Its data volume is kept. Run before staging
# the postgres stack. Under Docker, `up --remove-orphans` removes the container.
prepare_pgadmin() {
    local qdir="${QUADLET_DIR:-$HOME/.config/containers/systemd}" had=false
    ensure_env_value PGADMIN_DEFAULT_EMAIL admin@example.com || return 1
    # pgAdmin rejects .local addresses, which earlier versions' .env.example had.
    case "$(get_env_value PGADMIN_DEFAULT_EMAIL 2>/dev/null || true)" in
        admin@homelab.local | admin@ai-engineering-lab.local)
            _write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" PGADMIN_DEFAULT_EMAIL \
                PGADMIN_DEFAULT_EMAIL=admin@example.com || return 1
            echo "  Changed PGADMIN_DEFAULT_EMAIL to admin@example.com"
            ;;
    esac
    ensure_real_secret PGADMIN_DEFAULT_PASSWORD ailab-pgadmin-data || return 1
    if is_docker; then
        engine container inspect ailab-cloudbeaver &>/dev/null && had=true
    elif [ -f "$qdir/ailab-cloudbeaver.container" ]; then
        had=true
        systemctl --user stop ailab-cloudbeaver.service 2>/dev/null || true
        rm -f "$qdir/ailab-cloudbeaver.container" "$qdir/ailab-cloudbeaver-data.volume"
        systemctl --user daemon-reload || return 1
    fi
    [ "$had" = true ] || return 0
    ui_warning "CloudBeaver is replaced by pgAdmin (port 5050). Its data volume is kept."
    echo "    When you don't need it: $(is_docker && echo docker || echo podman) volume rm ailab-cloudbeaver-data"
    echo "    A firewall rule for its port stays too: sudo ufw delete allow 8978/tcp"
}

# pgadmin-servers.json, in <dir>: the server pgAdmin registers on its first
# start. It holds no password; pgAdmin asks for it when connecting.
write_pgadmin_servers() {
    local f="$1/pgadmin-servers.json" db dbuser
    db=$(get_env_value POSTGRES_DB 2>/dev/null || true)
    dbuser=$(get_env_value POSTGRES_USER 2>/dev/null || true)
    cat > "$f" << JSON
{
  "Servers": {
    "1": {
      "Name": "AI Engineering Lab (PostgreSQL)",
      "Group": "Servers",
      "Host": "ailab-postgres",
      "Port": 5432,
      "MaintenanceDB": "${db:-postgres}",
      "Username": "${dbuser:-postgres}",
      "SSLMode": "prefer"
    }
  }
}
JSON
    # pgAdmin runs as its own user inside the container.
    chmod 644 "$f"
}

# langfuse.env, in <dir>, is every setting the four Langfuse containers read,
# made from .env (the secrets and the S3_* settings) so that update.sh, which
# copies the shipped file again, never leaves the empty template. Not sourced
# anywhere: the runtimes read it as an environment file (KEY=value lines).
write_langfuse_env() {
    local f="$1/langfuse.env" pgpass pg host bucket ep
    local g=get_env_value
    env_has LANGFUSE_SALT || { : > "$f"; return 0; }  # not set up yet: install-langfuse.sh does it
    load_config 2>/dev/null || true
    pgpass=$($g LANGFUSE_DB_PASSWORD)
    pg=$(lab_endpoint postgres ailab-postgres 5432 5432)
    bucket=$($g S3_BUCKET_LANGFUSE 2>/dev/null || echo langfuse)
    ep=$($g S3_ENDPOINT 2>/dev/null || true)
    host=$($g LANGFUSE_URL 2>/dev/null || echo http://localhost:3001)
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        echo "NEXTAUTH_URL=$host"
        echo "NEXTAUTH_SECRET=$($g LANGFUSE_NEXTAUTH_SECRET)"
        echo "SALT=$($g LANGFUSE_SALT)"
        echo "ENCRYPTION_KEY=$($g LANGFUSE_ENCRYPTION_KEY)"
        echo "TELEMETRY_ENABLED=false"
        echo "DATABASE_URL=postgresql://langfuse:${pgpass}@${pg}/langfuse"
        echo "CLICKHOUSE_URL=http://ailab-clickhouse:8123"
        echo "CLICKHOUSE_MIGRATION_URL=clickhouse://ailab-clickhouse:9000"
        echo "CLICKHOUSE_USER=langfuse"
        echo "CLICKHOUSE_PASSWORD=$($g LANGFUSE_CLICKHOUSE_PASSWORD)"
        echo "CLICKHOUSE_CLUSTER_ENABLED=false"
        echo "REDIS_HOST=ailab-valkey"
        echo "REDIS_PORT=6379"
        local kind
        for kind in EVENT MEDIA; do
            echo "LANGFUSE_S3_${kind}_UPLOAD_BUCKET=$bucket"
            echo "LANGFUSE_S3_${kind}_UPLOAD_REGION=$($g S3_REGION 2>/dev/null || echo auto)"
            echo "LANGFUSE_S3_${kind}_UPLOAD_ENDPOINT=$ep"
            echo "LANGFUSE_S3_${kind}_UPLOAD_ACCESS_KEY_ID=$($g S3_ACCESS_KEY_ID 2>/dev/null || true)"
            echo "LANGFUSE_S3_${kind}_UPLOAD_SECRET_ACCESS_KEY=$($g S3_SECRET_ACCESS_KEY 2>/dev/null || true)"
            echo "LANGFUSE_S3_${kind}_UPLOAD_FORCE_PATH_STYLE=true"
        done
        echo "LANGFUSE_S3_EVENT_UPLOAD_PREFIX=events/"
        echo "LANGFUSE_S3_MEDIA_UPLOAD_PREFIX=media/"
        echo "LANGFUSE_INIT_ORG_ID=ailab"
        echo "LANGFUSE_INIT_ORG_NAME=AI-LAB"
        echo "LANGFUSE_INIT_PROJECT_ID=ailab"
        echo "LANGFUSE_INIT_PROJECT_NAME=ai-lab"
        echo "LANGFUSE_INIT_PROJECT_PUBLIC_KEY=$($g LANGFUSE_PUBLIC_KEY)"
        echo "LANGFUSE_INIT_PROJECT_SECRET_KEY=$($g LANGFUSE_SECRET_KEY)"
        echo "LANGFUSE_INIT_USER_EMAIL=admin@ailab.local"
        echo "LANGFUSE_INIT_USER_NAME=admin"
        echo "LANGFUSE_INIT_USER_PASSWORD=$($g LANGFUSE_ADMIN_PASSWORD)"
    } > "$f.new"
    chmod 600 "$f.new"
    mv -f "$f.new" "$f"
}

# LiteLLM sends its traces to Langfuse once the project keys are in .env
# (install-langfuse.sh puts them there). Appended to the deployed copy of the
# config, which the shipped file is copied over on every update.
write_litellm_callbacks() {
    local f="$1"
    [ -f "$f" ] || return 0
    env_has LANGFUSE_PUBLIC_KEY && env_has LANGFUSE_HOST || return 0
    grep -q 'success_callback' "$f" && return 0
    printf '  success_callback: ["langfuse"]\n  failure_callback: ["langfuse"]\n' >> "$f"
}

# ── Pipelines ─────────────────────────────────────────────────
# pipelines.env and airflow-passwords.json, in <dir>: what the four Airflow
# containers read, made from .env on every install and update (the shipped
# files are empty templates). pipelines.env also carries the lab's connections
# for DAGs: the "lab" PostgreSQL database and LiteLLM.
write_pipelines_env() {
    local f="$1/pipelines.env" g=get_env_value pg url
    if ! env_has AIRFLOW_FERNET_KEY; then
        : > "$f"; echo '{}' > "$1/airflow-passwords.json"
        return 0
    fi
    load_config 2>/dev/null || true
    pg=$(lab_endpoint postgres ailab-postgres 5432 5432)
    url=$($g PIPELINES_URL 2>/dev/null || echo http://localhost:8085)
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        echo "AIRFLOW__CORE__EXECUTOR=LocalExecutor"
        echo "AIRFLOW__CORE__LOAD_EXAMPLES=false"
        echo "AIRFLOW__CORE__FERNET_KEY=$($g AIRFLOW_FERNET_KEY)"
        echo "AIRFLOW__API_AUTH__JWT_SECRET=$($g AIRFLOW_JWT_SECRET)"
        echo "AIRFLOW__API__BASE_URL=$url"
        echo "AIRFLOW__CORE__EXECUTION_API_SERVER_URL=http://ailab-airflow-api:8080/execution/"
        echo "AIRFLOW__DATABASE__SQL_ALCHEMY_CONN=postgresql+psycopg2://airflow:$($g PIPELINES_DB_PASSWORD)@${pg}/airflow"
        echo "AIRFLOW__CORE__SIMPLE_AUTH_MANAGER_USERS=admin:admin"
        echo "AIRFLOW__CORE__SIMPLE_AUTH_MANAGER_PASSWORDS_FILE=/opt/airflow/simple_auth_manager_passwords.json"
        echo "AIRFLOW_CONN_LAB_PG=postgresql://lab:$($g LAB_DB_PASSWORD)@${pg}/lab"
        echo "LAB_PG_HOST=${pg%:*}"
        echo "LAB_PG_PORT=${pg##*:}"
        echo "LAB_PG_DATABASE=lab"
        echo "LAB_PG_USER=lab"
        echo "LAB_PG_PASSWORD=$($g LAB_DB_PASSWORD)"
        echo "LAB_OPENAI_BASE_URL=http://$(lab_endpoint llm ailab-litellm 4000 4000)/v1"
        echo "LAB_OPENAI_API_KEY=$($g LITELLM_MASTER_KEY 2>/dev/null || true)"
    } > "$f.new"
    chmod 600 "$f.new"
    mv -f "$f.new" "$f"
    printf '{"admin": "%s"}\n' "$($g AIRFLOW_ADMIN_PASSWORD)" > "$1/airflow-passwords.json.new"
    chmod 600 "$1/airflow-passwords.json.new"
    mv -f "$1/airflow-passwords.json.new" "$1/airflow-passwords.json"
}

# ── Monitoring ────────────────────────────────────────────────
# Where the agents' files live on a server (the container-name textfile).
AI_ENGINEERING_LAB_AGENT_DIR="${AI_ENGINEERING_LAB_AGENT_DIR:-$HOME/.config/ai-engineering-lab/agent}"
# Servers whose agent runs the GPU exporter, besides this one when gpu_ready
# (comma-separated names, in .env as MONITORING_GPU_SERVERS).

# Prometheus's scrape targets (prometheus-agents.json in <dir>): one node and
# one cAdvisor entry per server, plus a GPU entry where there is a GPU. This
# server's agent is reached by container name over ailab-net (it works whatever
# address the ports are published on); other servers by their address.
write_monitoring_targets() {
    local dir="$1" out="$1/prometheus-agents.json" name addr first=true gpus
    local -a names
    load_config 2>/dev/null || true
    gpus=",$(get_env_value MONITORING_GPU_SERVERS 2>/dev/null || true),"
    local here="${THIS_SERVER:-$(hostname -s 2>/dev/null || echo local)}"
    if [ "${DEPLOYMENT_MODE:-single}" = multi ] && [ ${#SERVER_NAMES[@]} -gt 0 ]; then
        names=("${SERVER_NAMES[@]}")
    else
        names=("$here")
    fi
    local entry json="["
    for name in "${names[@]}"; do
        local node cad gpu has_gpu=false
        if [ "$name" = "$here" ]; then
            node="ailab-node-exporter:9100" cad="ailab-cadvisor:8080" gpu="ailab-gpu-exporter:9835"
            ! gpu_ready || has_gpu=true
        else
            addr="${SERVER_ADDR[$name]:-}"
            [ -n "$addr" ] || continue
            node="$addr:9100" cad="$addr:9180" gpu="$addr:9835"
        fi
        [[ "$gpus" != *",$name,"* ]] || has_gpu=true
        for entry in "node $node" "cadvisor $cad"; do
            [ "$first" = true ] || json+=","
            first=false
            json+="{\"targets\":[$(json_str "${entry#* }")],\"labels\":{\"server\":$(json_str "$name"),\"agent\":$(json_str "${entry%% *}")}}"
        done
        if [ "$has_gpu" = true ]; then
            json+=",{\"targets\":[$(json_str "$gpu")],\"labels\":{\"server\":$(json_str "$name"),\"agent\":\"gpu\"}}"
        fi
    done
    printf '%s]\n' "$json" > "$out"
}

# Docker's cgroups name a container by ID only; this writes the lab's
# containers (id → name) for node-exporter's textfile collector, so Prometheus
# can name them with no runtime socket mounted into any container. Podman's
# cgroups carry the unit name, so nothing is needed there. Cheap: the quiet
# refresh_dashboard_status calls it.
write_agent_container_names() {
    is_docker || return 0
    local dir="$AI_ENGINEERING_LAB_AGENT_DIR/textfile" tmp
    [ -d "$dir" ] || return 0
    local here="${THIS_SERVER:-$(hostname -s 2>/dev/null || echo local)}"
    tmp=$(mktemp "$dir/.names.XXXXXX") || return 0
    {
        echo "# HELP ailab_container_info The lab's containers: ID to name."
        echo "# TYPE ailab_container_info gauge"
        engine ps --no-trunc --filter name=ailab- --format '{{.ID}} {{.Names}}' 2>/dev/null \
            | awk -v s="$here" 'NF == 2 { printf "ailab_container_info{server=\"%s\",container_id=\"%s\",name=\"%s\"} 1\n", s, $1, $2 }'
    } > "$tmp" || { rm -f "$tmp"; return 0; }
    chmod 644 "$tmp"
    mv -f "$tmp" "$dir/ailab-containers.prom"
}

# Fill the dashboard's volumes, which must already exist: its Caddyfile, with
# ── Dashboard: catalog.json, status.json and the site, in the ailab-dashboard-app volume ──
# Nothing is written to the repo: generated files go into the volume through a
# helper container.

# The version of the dashboard's JSON files (docs/stacks/dashboard.md). Raise it
# when a field is removed, renamed or changes meaning; adding one doesn't.
DASHBOARD_SCHEMA=2

# json_str <text> — the text as a JSON string, escaped.
json_str() {
    local s="$1"
    s=${s//\\/\\\\}
    s=${s//\"/\\\"}
    s=${s//$'\n'/\\n}
    s=${s//$'\r'/\\r}
    s=${s//$'\t'/\\t}
    # Any other control character becomes a space: none belongs in this data.
    s=$(printf '%s' "$s" | tr '\000-\010\013\014\016-\037' ' ')
    printf '"%s"' "$s"
}

# json_list <csv> — a JSON array of strings.
json_list() {
    local -a items=()
    local i out="" first=true
    IFS=',' read -ra items <<< "$1"
    for i in "${items[@]}"; do
        [ -n "$i" ] || continue
        [ "$first" = true ] || out+=","
        first=false
        out+="$(json_str "$i")"
    done
    printf '[%s]' "$out"
}

# A fresh catalog.json and the repo's docs into ailab-dashboard-app; the site
# itself is in the image. Shared by install-dashboard.sh, update.sh and apply_registry_here. Needs
# PROJECT_DIR set by the caller.
seed_dashboard() {
    local catalog
    catalog=$("$PROJECT_DIR/scripts/catalog.sh") || return 1
    printf '%s\n' "$catalog" | _dashboard_write catalog.json || return 1
    _dashboard_write_docs
}

# docs/ into the volume's docs/, swapped in whole so removed pages don't stay.
_dashboard_write_docs() {
    # shellcheck disable=SC2016
    tar -C "$PROJECT_DIR/docs" -cf - . | engine run --rm -i -v "ailab-dashboard-app:/v:Z" "$HELPER_IMAGE" sh -c '
        rm -rf /v/docs.new && mkdir -p /v/docs.new && tar -C /v/docs.new -xf - &&
            chmod -R u=rwX,go=rX /v/docs.new && rm -rf /v/docs && mv /v/docs.new /v/docs
    '
}

# This server's name, the same in status.json and servers.json. Needs load_config.
this_server_name() { echo "${THIS_SERVER:-$(hostname -s 2>/dev/null || echo local)}"; }

# The scan fields the dashboard may show. It has no login, so this is a short
# list: no public addresses, open ports, firewall state or provider.
_DASHBOARD_PROFILE_TEXT=(scanned_at arch cpu_model gpu gpu_model os_id os_version)
_DASHBOARD_PROFILE_NUMBERS=(cpus ram_total_mb disk_free_storage_gb gpu_count gpu_vram_mb)

# _profile_json <profile file> — those fields as an object, unknown ones as
# null; "null" when there is no profile this version can read.
_profile_json() {
    local file="$1" key v sep=""
    if [ "$(server_profile_get format "$file" || true)" != "$SERVER_PROFILE_FORMAT" ]; then
        printf 'null'
        return 0
    fi
    printf '{'
    for key in "${_DASHBOARD_PROFILE_TEXT[@]}"; do
        v=$(server_profile_get "$key" "$file" || true)
        case "$v" in ""|unknown) v=null ;; *) v=$(json_str "$v") ;; esac
        printf '%s"%s":%s' "$sep" "$key" "$v"
        sep=,
    done
    for key in "${_DASHBOARD_PROFILE_NUMBERS[@]}"; do
        v=$(server_profile_get "$key" "$file" || true)
        [[ "$v" =~ ^(0|[1-9][0-9]*)$ ]] || v=null
        printf ',"%s":%s' "$key" "$v"
    done
    printf '}'
}

# servers.json: every server in the registry (or just this one), what is placed
# on it and its last scan. Never scans, and never includes the SSH user or repo
# path. Needs load_config.
dashboard_servers_json() {
    local here mode="${DEPLOYMENT_MODE:-single}" name address profile placed sep=""
    local serial="${REGISTRY_SERIAL:-0}"
    local -a names
    here=$(this_server_name)
    if [ "$mode" = multi ] && [ ${#SERVER_NAMES[@]} -gt 0 ]; then
        names=("${SERVER_NAMES[@]}")
    else
        mode=single
        names=("$here")
    fi
    [[ "$serial" =~ ^[0-9]+$ ]] || serial=0
    printf '{"schema":%s,"generated":%s,' "$DASHBOARD_SCHEMA" "$(json_str "$(date -u +%Y-%m-%dT%H:%M:%SZ)")"
    printf '"mode":%s,"this_server":%s,"registry_serial":%s,"servers":[' \
        "$(json_str "$mode")" "$(json_str "$here")" "$serial"
    for name in "${names[@]}"; do
        address=null placed=""
        if [ "$mode" = multi ]; then
            address=$(json_str "${SERVER_ADDR[$name]:-}")
            placed=$(stacks_on_server "$name")
        fi
        # This server's own scan is the newest; the others come from placement.
        profile="$AI_ENGINEERING_LAB_SERVER_PROFILES/$name"
        if [ "$name" = "$here" ] && [ -r "$AI_ENGINEERING_LAB_PROFILE" ]; then
            profile="$AI_ENGINEERING_LAB_PROFILE"
        fi
        printf '%s{"name":%s,"address":%s,"placed":%s,"profile":%s}' "$sep" \
            "$(json_str "$name")" "$address" "$(json_list "$placed")" "$(_profile_json "$profile")"
        sep=,
    done
    printf ']}\n'
}

# What is installed and running on this server, as "key value" lines. Needs
# refresh_states and load_config. It is what another server sends over SSH: the
# receiver checks every line and builds the JSON itself (dashboard_status_json).
_status_report() {
    local stack svc st state running total used=0 lines
    local -a svcs
    printf 'schema %s\n' "$DASHBOARD_SCHEMA"
    printf 'updated %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'lab_version %s\n' "$(cat "$_AI_ENGINEERING_LAB_REPO/VERSION" 2>/dev/null || echo unknown)"
    printf 'runtime %s\n' "${AI_ENGINEERING_LAB_RUNTIME:-}"
    printf 'host_ram_mb %s\n' "$(host_ram_mb)"
    local result last_run last_ok
    if result=$(backup_status_get result); then
        last_run=$(backup_status_get last_run) || last_run=""
        last_ok=$(backup_status_get last_ok) || last_ok=""
        [[ "$last_run" =~ ^[0-9]+$ ]] || last_run=null
        [[ "$last_ok" =~ ^[0-9]+$ ]] || last_ok=null
        printf 'backup %s %s %s\n' "$result" "$last_run" "$last_ok"
    fi
    for stack in "${STACK_ORDER[@]}"; do
        running=0 total=0 lines=""
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do
            st="${SVC_STATE[$svc]:-}"
            [ -n "$st" ] || continue
            total=$((total + 1))
            [ "$st" != running ] || running=$((running + 1))
            lines+="service $svc $st"$'\n'
        done
        if [ "$total" -eq 0 ]; then
            state="not-installed"
            if [ "${DEPLOYMENT_MODE:-single}" = "multi" ] && ! is_local_stack "$stack"; then state="elsewhere"; fi
            if stack_external "$stack"; then state="external"; fi
        elif [ "$running" -eq "${#svcs[@]}" ]; then state="running"
        elif [ "$running" -gt 0 ]; then state="partial"
        elif [[ "$lines" == *" failed"$'\n'* ]]; then state="failed"
        else state="stopped"
        fi
        [ "$total" -eq 0 ] || used=$((used + ${STACK_RAM_MB[$stack]:-0}))
        printf 'stack %s %s\n%s' "$stack" "$state" "$lines"
    done
    printf 'installed_ram_mb %s\n' "$used"
}

# dashboard_status_json <server> — a status report on stdin as status.json.
# Fails, printing nothing, on any line it doesn't expect: the report may come
# from another server. Needs load_config.
dashboard_status_json() {
    local server="$1" key a b c extra
    local updated="" version="" runtime="" host_ram="" used="" schema="" backup=null
    local stacks="" stack="" state="" services=""
    local num='^(0|[1-9][0-9]{0,11})$' name='^[a-z0-9][a-z0-9-]{0,63}$'

    _close_stack() {
        [ -n "$stack" ] || return 0
        stacks+="${stacks:+,}$(json_str "$stack"):{\"state\":$(json_str "$state"),\"host\":$(json_str "$(get_stack_host "$stack")"),\"services\":{$services}}"
        stack="" services=""
    }

    while read -r key a b c extra; do
        [ -z "$extra" ] || return 1
        case "$key" in
            schema) [ "$a" = "$DASHBOARD_SCHEMA" ] || return 1; schema="$a" ;;
            updated) [[ "$a" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || return 1; updated="$a" ;;
            lab_version) [[ "$a" =~ ^[A-Za-z0-9.+_-]{1,32}$ ]] || return 1; version="$a" ;;
            runtime) [[ "$a" =~ ^(podman|docker)?$ ]] || return 1; runtime="$a" ;;
            host_ram_mb) [[ "$a" =~ $num ]] || return 1; host_ram="$a" ;;
            installed_ram_mb) [[ "$a" =~ $num ]] || return 1; used="$a" ;;
            backup)
                [[ "$a" =~ ^[A-Za-z0-9_-]{1,32}$ ]] || return 1
                [[ "$b" =~ $num || "$b" = null ]] || return 1
                [[ "$c" =~ $num || "$c" = null ]] || return 1
                backup="{\"result\":$(json_str "$a"),\"last_run\":$b,\"last_ok\":$c}" ;;
            stack)
                [[ "$a" =~ $name ]] || return 1
                case "$b" in running|partial|failed|stopped|not-installed|elsewhere|external) ;; *) return 1 ;; esac
                _close_stack
                stack="$a" state="$b" ;;
            service)
                [ -n "$stack" ] && [[ "$a" =~ ^[a-z0-9][a-z0-9-]{0,63}\.service$ ]] || return 1
                case "$b" in running|stopped|failed) ;; *) return 1 ;; esac
                services+="${services:+,}$(json_str "$a"):$(json_str "$b")" ;;
            *) return 1 ;;
        esac
    done
    _close_stack
    [ -n "$schema" ] && [ -n "$updated" ] && [ -n "$host_ram" ] && [ -n "$used" ] || return 1
    printf '{"schema":%s,"updated":"%s","lab_version":%s,"runtime":%s,"host_ram_mb":%s,"this_server":%s,"backup":%s,"installed_ram_mb":%s,"stacks":{%s}}\n' \
        "$schema" "$updated" "$(json_str "$version")" "$(json_str "$runtime")" "$host_ram" \
        "$(json_str "$server")" "$backup" "$used" "$stacks"
}

# The other server the dashboard is placed on, or nothing. Needs load_config.
dashboard_remote_host() {
    [ "${DEPLOYMENT_MODE:-single}" = multi ] || return 0
    local host
    host=$(server_of_stack dashboard)
    [ -n "$host" ] && [ -n "${THIS_SERVER:-}" ] && [ "$host" != "$THIS_SERVER" ] \
        && [ -n "${SERVER_ADDR[$host]:-}" ] || return 0
    echo "$host"
}

# stdin into a file in the dashboard volume, swapped in whole so the page never
# reads half of one. Usage: _dashboard_write <path in the volume>
_dashboard_write() {
    # The script is for the container's sh, so $1 stays unexpanded here.
    # shellcheck disable=SC2016
    engine run --rm -i -v "ailab-dashboard-app:/v:Z" "$HELPER_IMAGE" sh -c '
        f="/v/$1"
        mkdir -p "$(dirname "$f")" && cat > "$f.tmp" && chmod 644 "$f.tmp" && mv -f "$f.tmp" "$f"
    ' sh "$1"
}

# status.json and servers.json into the dashboard volume here, or, when the
# dashboard is on another server, this server's report to it over SSH. Does
# nothing when there is no dashboard or the runtime can't be queried.
write_dashboard_status() {
    load_config 2>/dev/null || true
    local remote report
    remote=$(dashboard_remote_host)
    [ -n "$remote" ] || engine volume inspect ailab-dashboard-app &>/dev/null || return 0
    refresh_states --no-sudo
    [ "$STATES_KNOWN" = true ] && [ "$RT_STATUS" = ok ] || return 0
    load_config 2>/dev/null || true
    report=$(_status_report)

    if [ -n "$remote" ]; then
        server_ssh "$remote" \
            "cd ${SERVER_REPO[$remote]} && ./scripts/sync-servers.sh --receive-status $THIS_SERVER" \
            <<< "$report" >/dev/null
        return
    fi
    local json
    json=$(dashboard_status_json "$(this_server_name)" <<< "$report") || return 1
    printf '%s\n' "$json" | _dashboard_write status.json
    dashboard_servers_json | _dashboard_write servers.json
}

# Take another server's status report on stdin into status/<name>.json.
# Usage: receive_dashboard_status <server name>
receive_dashboard_status() {
    local name="$1" json
    load_config 2>/dev/null || true
    if [ -z "${SERVER_ADDR[$name]:-}" ] || [ "$name" = "${THIS_SERVER:-}" ]; then
        echo "Rejected: '$name' isn't another server in this list"
        return 1
    fi
    if [ "$(runtime_status)" != ok ] || ! engine volume inspect ailab-dashboard-app &>/dev/null; then
        echo "Rejected: no dashboard here"
        return 3
    fi
    if ! json=$(head -c 65536 | dashboard_status_json "$name"); then
        echo "Rejected: not a status report this version reads"
        return 1
    fi
    printf '%s\n' "$json" | _dashboard_write "status/$name.json"
}

# ── Status timer: the same write, once a minute (scripts/status-timer.sh) ──

STATUS_UNIT="ai-engineering-lab-status"

status_timer_installed() { [ -f "$BACKUP_UNIT_DIR/$STATUS_UNIT.timer" ]; }

# Wanted where the dashboard is installed, and, with several servers, on every
# other server once the dashboard is placed on one.
status_timer_wanted() {
    load_config 2>/dev/null || true
    [ -n "$(dashboard_remote_host)" ] && return 0
    is_local_stack dashboard && is_stack_installed dashboard
}

status_timer_enable() {
    command -v systemctl &>/dev/null || return 1
    local script="$_AI_ENGINEERING_LAB_REPO/scripts/status-timer.sh"
    script="${script//%/%%}"
    mkdir -p "$BACKUP_UNIT_DIR" || return 1
    printf '[Unit]\nDescription=AI-LAB dashboard status\n\n[Service]\nType=oneshot\nExecStart="%s" run\nTimeoutStartSec=50\nNice=10\n' \
        "$script" > "$BACKUP_UNIT_DIR/$STATUS_UNIT.service" || return 1
    printf '[Unit]\nDescription=AI-LAB dashboard status\n\n[Timer]\nOnStartupSec=1min\nOnUnitActiveSec=1min\nAccuracySec=5s\n\n[Install]\nWantedBy=timers.target\n' \
        > "$BACKUP_UNIT_DIR/$STATUS_UNIT.timer" || return 1
    systemctl --user daemon-reload && systemctl --user enable --now "$STATUS_UNIT.timer"
}

status_timer_disable() {
    status_timer_installed || return 0
    systemctl --user disable --now "$STATUS_UNIT.timer" 2>/dev/null || true
    rm -f "$BACKUP_UNIT_DIR/$STATUS_UNIT.timer" "$BACKUP_UNIT_DIR/$STATUS_UNIT.service"
    systemctl --user daemon-reload 2>/dev/null || true
}

# Turn the timer on or off to match. Best effort.
sync_status_timer() {
    if status_timer_wanted; then
        status_timer_installed || status_timer_enable >/dev/null 2>&1 \
            || ui_warning "Couldn't turn on the status timer: ./scripts/status-timer.sh enable"
    else
        status_timer_disable
    fi
}

# Best effort: a failed refresh never fails the step that called it.
refresh_dashboard_status() {
    write_agent_container_names || true
    write_dashboard_status >/dev/null 2>&1 || true
}

# Print how to check on a stack's services after install.
print_status_hint() {
    local stack="$1"
    local svc
    local -a svcs
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
    access_hint
    echo "Check status:"
    echo "  ./scripts/health.sh $stack"
    for svc in "${svcs[@]}"; do
        if is_docker; then
            echo "  docker logs -f $(svc_container "$svc")"
        else
            echo "  systemctl --user status $svc"
        fi
    done
}

# ──────────────────────────────────────────────────────────────
# Host / package helpers (setup-*.sh, update-runtime.sh, uninstall-runtime.sh,
# upgrade-os.sh)
# ──────────────────────────────────────────────────────────────

# What a full runtime uninstall purges (only those actually installed; a
# package the other runtime or anything else still needs is kept).
PODMAN_PURGE_PACKAGES=(podman podman-docker podman-compose buildah skopeo conmon
    containers-common golang-github-containers-common golang-github-containers-image
    containernetworking-plugins netavark aardvark-dns slirp4netns passt
    fuse-overlayfs catatonit crun uidmap)
DOCKER_PURGE_PACKAGES=(docker-ce docker-ce-cli containerd.io docker-buildx-plugin
    docker-compose-plugin docker-ce-rootless-extras docker.io docker-compose
    docker-compose-v2 docker-doc containerd runc)

# Install state: what the project's setup scripts changed on this host
# (lingering, docker group, AppArmor profile, ...), so an uninstall undoes
# only those. Kept outside ~/.config/containers, which a Podman uninstall
# deletes.
AI_ENGINEERING_LAB_STATE_FILE="${AI_ENGINEERING_LAB_STATE_FILE:-$HOME/.config/ai-engineering-lab/install-state}"
get_state() {
    [ -f "$AI_ENGINEERING_LAB_STATE_FILE" ] || return 1
    local line
    line=$(grep -E "^${1}=" "$AI_ENGINEERING_LAB_STATE_FILE" 2>/dev/null | tail -1) || return 1
    [ -n "$line" ] || return 1
    echo "${line#*=}"
}
set_state() {
    _write_key_line "$AI_ENGINEERING_LAB_STATE_FILE" "$1" "$1=$2"
}
unset_state() {
    [ -f "$AI_ENGINEERING_LAB_STATE_FILE" ] || return 0
    sed -i "/^${1}=/d" "$AI_ENGINEERING_LAB_STATE_FILE"
}

PODMAN_PACKAGES=(podman)
DOCKER_PACKAGES=(docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin)
DOCKER_ROOTLESS_PACKAGES=(docker-ce-rootless-extras uidmap)
# Distro/unofficial packages Docker's install guide says to remove first.
DOCKER_CONFLICT_PACKAGES=(docker.io docker-compose docker-compose-v2 docker-doc containerd runc)
DOCKER_APT_SOURCE="/etc/apt/sources.list.d/docker.sources"
DOCKER_APT_KEY="/etc/apt/keyrings/docker.asc"

# Exit unless this is Ubuntu 24.04 or newer.
check_supported_os() {
    if [ ! -f /etc/os-release ]; then
        ui_error "/etc/os-release not found"
        exit 1
    fi
    local ID="" VERSION_ID="" PRETTY_NAME=""
    # shellcheck disable=SC1091
    source /etc/os-release
    if [ "$ID" = "ubuntu" ] && dpkg --compare-versions "${VERSION_ID:-0}" ge 24.04; then
        ui_success "Ubuntu ${VERSION_ID} detected"
    else
        ui_error "Expected Ubuntu 24.04 or newer, found ${PRETTY_NAME:-unknown}"
        exit 1
    fi
}

# Ubuntu codename of this host, e.g. "noble".
os_codename() {
    # shellcheck disable=SC1091
    (source /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
}

# Installed packages out of the given list (one per line).
installed_packages() {
    local pkg out
    for pkg in "$@"; do
        out=$(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null) || out=""
        if [[ "$out" == *"install ok installed"* ]]; then
            echo "$pkg"
        fi
    done
}

# Codename to use for Docker's apt repo: this host's if Docker publishes it,
# else the newest LTS it does publish (new Ubuntu releases can lag a while).
docker_repo_codename() {
    local c
    for c in "$(os_codename)" resolute noble; do
        if curl -fsI "https://download.docker.com/linux/ubuntu/dists/${c}/Release" &>/dev/null; then
            echo "$c"
            return
        fi
    done
    os_codename
}

# (Re)write Docker's apt key and deb822 source for the given (or detected) codename.
write_docker_apt_source() {
    local codename="${1:-$(docker_repo_codename)}"
    sudo install -m 0755 -d /etc/apt/keyrings
    sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o "$DOCKER_APT_KEY"
    sudo chmod a+r "$DOCKER_APT_KEY"
    printf 'Types: deb\nURIs: https://download.docker.com/linux/ubuntu\nSuites: %s\nComponents: stable\nSigned-By: %s\n' \
        "$codename" "$DOCKER_APT_KEY" | sudo tee "$DOCKER_APT_SOURCE" >/dev/null
    ui_success "Docker apt repository set to '${codename}'"
}

# Throwaway image used for volume seeding, backup and restore.
HELPER_IMAGE="${HELPER_IMAGES[0]}"

# ──────────────────────────────────────────────────────────────
# Helper: iterate comma-separated values
# Usage: csv_split "a,b,c" and iterate with: for item in "${CSV_RESULT[@]}"
# Or inline: IFS=',' read -ra items <<< "a,b,c"
# ──────────────────────────────────────────────────────────────

# Get display name for a service unit
service_display_name() {
    local svc="$1"
    local info="${SERVICE_INFO[$svc]:-}"
    echo "${info%%:*}"
}

# Get port for a service unit (empty if internal)
service_port() {
    local svc="$1"
    local info="${SERVICE_INFO[$svc]:-}"
    local rest="${info#*:}"
    echo "${rest%%:*}"
}

# Get protocol for a service unit
service_protocol() {
    local svc="$1"
    local info="${SERVICE_INFO[$svc]:-}"
    echo "${info##*:}"
}

# Map a service unit back to its stack key
service_to_stack() {
    local svc="$1"
    for stack in "${STACK_ORDER[@]}"; do
        if [[ ",${STACK_SERVICES[$stack]}," == *",$svc,"* ]]; then
            echo "$stack"
            return
        fi
    done
}

# Check if a stack has any installed service
is_stack_installed() {
    local key="$1"
    local svc
    local -a services
    IFS=',' read -ra services <<< "${STACK_SERVICES[$key]}"
    for svc in "${services[@]}"; do
        if [ "$(service_state "$svc")" != "not-installed" ]; then
            return 0
        fi
    done
    return 1
}

# ──────────────────────────────────────────────────────────────
# Server/deployment helpers
#
# Which server runs which stack is in the server registry
# ($AI_ENGINEERING_LAB_SERVERS), one file that is the same on every server:
#
#   serial <n>
#   server <name> <address> <ssh user> <repo path>
#   stack <stack> <server name>
#
# Whatever changes it (setup-servers.sh, migrate.sh) raises the serial and
# copies it to the other servers over SSH (push_registry, which runs
# `sync-servers.sh --receive` there). A server takes a copy only when its
# serial is higher than its own, so an old copy never replaces a newer one, and
# refuses a different copy with the same serial (two servers changed it at
# once). Which server this machine is (THIS_SERVER=) and DEPLOYMENT_MODE= stay
# in .ai-engineering-lab.conf. No registry means a single server.
#
# Names, addresses, users and paths are checked against _REG_* patterns when
# the file is read or changed; they go into SSH commands unquoted, so nothing
# outside those patterns is ever accepted.
#
# Older versions kept the layout in .ai-engineering-lab.conf as SERVER_COUNT
# and SERVER_<n>_NAME/IP/STACKS. Until the registry is first written it is read
# from there (REGISTRY_SOURCE=legacy, serial 0, SSH user and repo path guessed
# as this machine's); writing it removes those keys.
# ──────────────────────────────────────────────────────────────

_REG_NAME='^[A-Za-z0-9][A-Za-z0-9._-]{0,62}$'
_REG_ADDR='^[A-Za-z0-9][A-Za-z0-9.:-]{0,252}$'
_REG_USER='^[A-Za-z_][A-Za-z0-9._-]{0,31}$'
_REG_PATH='^/[A-Za-z0-9._/+@-]*$'
_REG_STACK='^[a-z0-9][a-z0-9-]*$'

REGISTRY_SERIAL=0
REGISTRY_SOURCE=""        # file, legacy, or empty when there is none
REGISTRY_ERROR=""         # why the registry file couldn't be read
SERVER_NAMES=()
declare -gA SERVER_ADDR=() SERVER_SSH_USER=() SERVER_REPO=() STACK_SERVER=()

_registry_reset() {
    REGISTRY_SERIAL=0 REGISTRY_SOURCE="" REGISTRY_ERROR=""
    SERVER_NAMES=()
    SERVER_ADDR=() SERVER_SSH_USER=() SERVER_REPO=() STACK_SERVER=()
}

# Is <value> a valid <kind> (name|addr|user|path|stack)?
registry_field_ok() {
    local re
    case "$1" in
        name) re="$_REG_NAME" ;; addr) re="$_REG_ADDR" ;; user) re="$_REG_USER" ;;
        path) re="$_REG_PATH" ;; stack) re="$_REG_STACK" ;; *) return 1 ;;
    esac
    [[ "$2" =~ $re ]]
}

# Read a registry file into SERVER_NAMES, SERVER_ADDR, SERVER_SSH_USER,
# SERVER_REPO, STACK_SERVER and REGISTRY_SERIAL. Returns 1, with the reason on
# stderr and nothing loaded, when any line is wrong.
parse_registry() {
    local file="$1" line kind a b c d extra n=0 err="" serial_seen=false s
    _registry_reset
    if [ ! -r "$file" ]; then
        echo "$file: can't be read" >&2
        return 1
    fi
    while IFS= read -r line || [ -n "$line" ]; do
        n=$((n + 1))
        line="${line%$'\r'}"
        case "$line" in ''|'#'*) continue ;; esac
        a="" b="" c="" d="" extra=""
        read -r kind a b c d extra <<< "$line"
        case "$kind" in
            serial)
                if [ "$serial_seen" = true ] || [ -n "$b" ] || ! [[ "$a" =~ ^[1-9][0-9]{0,8}$ ]]; then
                    err="line $n: expected one 'serial <number>' line"; break
                fi
                serial_seen=true
                REGISTRY_SERIAL="$a" ;;
            server)
                if [ -z "$d" ] || [ -n "$extra" ]; then
                    err="line $n: expected 'server <name> <address> <ssh user> <repo path>'"; break
                fi
                if ! registry_field_ok name "$a"; then err="line $n: bad server name '$a'"; break; fi
                if ! registry_field_ok addr "$b"; then err="line $n: bad address '$b'"; break; fi
                if ! registry_field_ok user "$c"; then err="line $n: bad SSH user '$c'"; break; fi
                if ! registry_field_ok path "$d"; then err="line $n: bad repo path '$d'"; break; fi
                if [ -n "${SERVER_ADDR[$a]:-}" ]; then err="line $n: server '$a' is listed twice"; break; fi
                for s in "${SERVER_NAMES[@]}"; do
                    if [ "${SERVER_ADDR[$s]}" = "$b" ]; then err="line $n: '$a' and '$s' have the same address"; break 2; fi
                done
                SERVER_NAMES+=("$a")
                SERVER_ADDR[$a]="$b" SERVER_SSH_USER[$a]="$c" SERVER_REPO[$a]="$d" ;;
            stack)
                if [ -z "$b" ] || [ -n "$c" ]; then err="line $n: expected 'stack <stack> <server>'"; break; fi
                if ! registry_field_ok stack "$a"; then err="line $n: bad stack name '$a'"; break; fi
                a=$(current_stack_key "$a")
                if [ -n "${STACK_SERVER[$a]:-}" ]; then err="line $n: stack '$a' is placed twice"; break; fi
                STACK_SERVER[$a]="$b" ;;
            *)
                err="line $n: unknown entry '$kind'"; break ;;
        esac
    done < "$file"
    if [ -z "$err" ]; then
        if [ "$serial_seen" = false ]; then
            err="no 'serial' line"
        elif [ ${#SERVER_NAMES[@]} -eq 0 ]; then
            err="no servers"
        else
            for s in "${!STACK_SERVER[@]}"; do
                if [ -z "${SERVER_ADDR[${STACK_SERVER[$s]}]:-}" ]; then
                    err="stack '$s' is on '${STACK_SERVER[$s]}', which isn't a listed server"; break
                fi
            done
        fi
    fi
    if [ -n "$err" ]; then
        _registry_reset
        echo "$file: $err" >&2
        return 1
    fi
    REGISTRY_SOURCE="file"
}

# The layout older versions kept in .ai-engineering-lab.conf (already sourced
# by load_config). A stack listed on two servers stays on the first.
_registry_from_legacy() {
    local i name_var ip_var stacks_var s
    local -a placed
    [ "${DEPLOYMENT_MODE:-}" = multi ] && [[ "${SERVER_COUNT:-}" =~ ^[0-9]+$ ]] || return 1
    for (( i=1; i<=SERVER_COUNT; i++ )); do
        name_var="SERVER_${i}_NAME" ip_var="SERVER_${i}_IP" stacks_var="SERVER_${i}_STACKS"
        [ -n "${!name_var:-}" ] || continue
        SERVER_NAMES+=("${!name_var}")
        SERVER_ADDR[${!name_var}]="${!ip_var:-}"
        SERVER_SSH_USER[${!name_var}]="${USER:-$(id -un)}"
        SERVER_REPO[${!name_var}]="$_AI_ENGINEERING_LAB_REPO"
        IFS=',' read -ra placed <<< "${!stacks_var:-}"
        for s in "${placed[@]}"; do
            [ -n "$s" ] && [ -z "${STACK_SERVER[$s]:-}" ] && STACK_SERVER[$s]="${!name_var}"
        done
    done
    [ ${#SERVER_NAMES[@]} -gt 0 ] || return 1
    REGISTRY_SOURCE=legacy
}

# Load the registry: the file when there is one (which makes this a
# multi-server setup), else the old layout in .ai-engineering-lab.conf.
# Returns 1 when there is neither, or the file is unreadable (REGISTRY_ERROR).
load_registry() {
    _registry_reset
    if [ -f "$AI_ENGINEERING_LAB_SERVERS" ]; then
        DEPLOYMENT_MODE=multi
        parse_registry "$AI_ENGINEERING_LAB_SERVERS" 2>/dev/null && return 0
        REGISTRY_ERROR=$(parse_registry "$AI_ENGINEERING_LAB_SERVERS" 2>&1 >/dev/null)
        return 1
    fi
    _registry_from_legacy
}

# Load .ai-engineering-lab.conf (THIS_SERVER, DEPLOYMENT_MODE, the runtime
# record) and the registry into the current shell. Returns 1 when neither
# exists.
load_config() {
    local v
    unset DEPLOYMENT_MODE THIS_SERVER SERVER_COUNT
    for v in $(compgen -v SERVER_); do
        [[ "$v" =~ ^SERVER_[0-9]+_ ]] && unset "$v"
    done
    if [ ! -f "$AI_ENGINEERING_LAB_CONF" ] && [ ! -f "$AI_ENGINEERING_LAB_SERVERS" ]; then
        _registry_reset
        return 1
    fi
    if [ -f "$AI_ENGINEERING_LAB_CONF" ]; then
        # shellcheck disable=SC1090
        source "$AI_ENGINEERING_LAB_CONF"
    fi
    load_registry || true
    return 0
}

# The registry's stacks: those in STACK_ORDER first, then any this version
# doesn't know (kept as they are), sorted.
_registry_stacks() {
    local s
    for s in "${STACK_ORDER[@]}"; do
        [ -n "${STACK_SERVER[$s]:-}" ] && echo "$s"
    done
    for s in "${!STACK_SERVER[@]}"; do
        [ -n "${STACK_NAMES[$s]:-}" ] || echo "$s"
    done | sort
}

# The loaded registry as file text.
registry_text() {
    local n s
    echo "# AI-LAB server registry: the same file on every server."
    echo "# Changed by ./scripts/setup-servers.sh and ./scripts/migrate.sh;"
    echo "# ./scripts/sync-servers.sh copies it to the other servers."
    echo "serial $REGISTRY_SERIAL"
    for n in "${SERVER_NAMES[@]}"; do
        echo "server $n ${SERVER_ADDR[$n]} ${SERVER_SSH_USER[$n]} ${SERVER_REPO[$n]}"
    done
    while IFS= read -r s; do
        [ -n "$s" ] && echo "stack $s ${STACK_SERVER[$s]}"
    done < <(_registry_stacks)
}

# Put a registry file in place as it is (checked first, swapped in whole),
# record multi-server mode and drop the old layout keys from
# .ai-engineering-lab.conf.
install_registry() {
    local src="$1" dest="$AI_ENGINEERING_LAB_SERVERS" tmp
    ( parse_registry "$src" >/dev/null ) || return 1
    mkdir -p "$(dirname "$dest")" || return 1
    tmp=$(mktemp "$dest.XXXXXX") || return 1
    if ! { cp "$src" "$tmp" && chmod 644 "$tmp" && mv "$tmp" "$dest"; }; then
        rm -f "$tmp"
        return 1
    fi
    if [ -f "$AI_ENGINEERING_LAB_CONF" ]; then
        sed -i -E '/^(SERVER_COUNT|SERVER_[0-9]+_(NAME|IP|STACKS))=/d' "$AI_ENGINEERING_LAB_CONF"
    fi
    set_config_value DEPLOYMENT_MODE multi
}

# Save the loaded registry (as changed by the registry_* setters) with the
# next serial.
write_registry() {
    local tmp rc=0
    tmp=$(mktemp) || return 1
    REGISTRY_SERIAL=$((REGISTRY_SERIAL + 1))
    { registry_text > "$tmp" && install_registry "$tmp"; } || rc=1
    rm -f "$tmp"
    if [ "$rc" -ne 0 ]; then REGISTRY_SERIAL=$((REGISTRY_SERIAL - 1)); fi
    return "$rc"
}

# Add a server, or change one, in the loaded registry (write_registry saves).
# Usage: registry_set_server <name> <address> <ssh user> <repo path>
registry_set_server() {
    local name="$1" addr="$2" user="$3" repo="$4" s
    registry_field_ok name "$name" || { echo "Not a valid server name: '$name'" >&2; return 1; }
    registry_field_ok addr "$addr" || { echo "Not a valid address: '$addr'" >&2; return 1; }
    registry_field_ok user "$user" || { echo "Not a valid SSH user: '$user'" >&2; return 1; }
    registry_field_ok path "$repo" || { echo "Not a valid repo path (absolute, no spaces): '$repo'" >&2; return 1; }
    for s in "${SERVER_NAMES[@]}"; do
        if [ "$s" != "$name" ] && [ "${SERVER_ADDR[$s]}" = "$addr" ]; then
            echo "$s already has the address $addr" >&2
            return 1
        fi
    done
    [ -n "${SERVER_ADDR[$name]:-}" ] || SERVER_NAMES+=("$name")
    SERVER_ADDR[$name]="$addr" SERVER_SSH_USER[$name]="$user" SERVER_REPO[$name]="$repo"
}

# Place a stack on a server in the loaded registry, or take it off any server
# with an empty name. This only records where it runs: it moves nothing.
# Usage: registry_place_stack <stack> [server]
registry_place_stack() {
    local stack="$1" server="${2:-}"
    registry_field_ok stack "$stack" || { echo "Not a valid stack name: '$stack'" >&2; return 1; }
    if [ -z "$server" ]; then
        unset 'STACK_SERVER[$stack]'
        return 0
    fi
    [ -n "${SERVER_ADDR[$server]:-}" ] || { echo "No server named '$server'" >&2; return 1; }
    STACK_SERVER[$stack]="$server"
}

# The server a stack is placed on (empty if none). Needs load_config first.
server_of_stack() { echo "${STACK_SERVER[$1]:-}"; }

# The stacks placed on a server, comma-separated. Needs load_config first.
stacks_on_server() {
    local s out=""
    while IFS= read -r s; do
        [ -n "$s" ] && [ "${STACK_SERVER[$s]}" = "$1" ] && out+="$s,"
    done < <(_registry_stacks)
    echo "${out%,}"
}

# Take a server out of the loaded registry (write_registry saves). A server
# that still has stacks placed on it is refused, unless --unplace, which drops
# those placements: the stacks' data stays on that server, untouched.
# Usage: registry_remove_server <name> [--unplace]
registry_remove_server() {
    local name="$1" unplace="${2:-}" s placed
    local -a kept=()
    [ -n "${SERVER_ADDR[$name]:-}" ] || { echo "No server named '$name'" >&2; return 1; }
    placed=$(stacks_on_server "$name")
    if [ -n "$placed" ]; then
        if [ "$unplace" != --unplace ]; then
            echo "$name still has stacks placed on it: $placed" >&2
            return 1
        fi
        for s in "${!STACK_SERVER[@]}"; do
            if [ "${STACK_SERVER[$s]}" = "$name" ]; then unset 'STACK_SERVER[$s]'; fi
        done
    fi
    for s in "${SERVER_NAMES[@]}"; do
        [ "$s" = "$name" ] || kept+=("$s")
    done
    SERVER_NAMES=("${kept[@]}")
    unset 'SERVER_ADDR[$name]' 'SERVER_SSH_USER[$name]' 'SERVER_REPO[$name]'
}

# Ask until the answer is a valid registry field (see registry_field_ok).
# Returns 1 when cancelled, so callers use: x=$(ask_registry_field ...) || stop
# Usage: ask_registry_field <kind> <prompt> [default]
ask_registry_field() {
    local kind="$1" prompt="$2" default="${3:-}" answer
    while true; do
        answer=$(ui_input "$prompt" "$default") || return 1
        if registry_field_ok "$kind" "$answer"; then
            echo "$answer"
            return
        fi
        case "$kind" in
            name) echo "  Letters, digits, '.', '_' and '-' only." >&2 ;;
            addr) echo "  An IP address or host name." >&2 ;;
            user) echo "  A user name (letters, digits, '.', '_', '-')." >&2 ;;
            path) echo "  An absolute path without spaces." >&2 ;;
        esac
    done
}

# Is THIS_SERVER one of the registry's servers?
this_server_listed() { [ -n "${THIS_SERVER:-}" ] && [ -n "${SERVER_ADDR[$THIS_SERVER]:-}" ]; }

# Check if a stack is assigned to THIS server (returns 0 = yes, 1 = no)
is_local_stack() {
    local stack="$1"
    stack_per_server "$stack" && return 0
    load_config 2>/dev/null || return 0  # no config = treat everything as local

    if [ "${DEPLOYMENT_MODE:-single}" != "multi" ]; then
        return 0  # single-server: everything is local
    fi
    [ -n "${STACK_SERVER[$stack]:-}" ] && [ "${STACK_SERVER[$stack]}" = "${THIS_SERVER:-}" ]
}

# Get the address of the server running a given stack (falls back to localhost)
get_stack_host() {
    local stack="$1" server
    load_config 2>/dev/null || { echo "localhost"; return; }
    server="${STACK_SERVER[$stack]:-}"
    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ] && [ -n "$server" ] && [ -n "${SERVER_ADDR[$server]:-}" ]; then
        echo "${SERVER_ADDR[$server]}"
    else
        echo "localhost"
    fi
}

# Print a warning if the user is installing a stack not assigned to this server
check_server_hint() {
    local stack="$1"
    # The menu's installer already dealt with the server list.
    [ -z "${AI_ENGINEERING_LAB_PLACEMENT_HANDLED:-}" ] || return 0
    load_config 2>/dev/null || return 0

    if [ "${DEPLOYMENT_MODE:-single}" != "multi" ]; then
        return 0
    fi

    if ! is_local_stack "$stack"; then
        local target
        target=$(server_of_stack "$stack")
        if [ -n "$target" ]; then
            echo -e "${YELLOW}Note:${NC} The '$stack' stack is assigned to ${target} (${SERVER_ADDR[$target]}), not this server."
        else
            echo -e "${YELLOW}Note:${NC} The '$stack' stack isn't assigned to any server."
        fi
        echo "      You can still install it here, but your server list says it belongs elsewhere."
        echo "      After installing, run ./scripts/servers.sh fix to update the list."
        echo
    fi
}

# Set POSTGRES_HOST in .env to the server PostgreSQL is on (multi-server only).
update_env_hosts() {
    [ -f "$AI_ENGINEERING_LAB_ENV_FILE" ] || return 0
    [ "${DEPLOYMENT_MODE:-single}" = "multi" ] || return 0
    local host current
    host=$(get_stack_host postgres)
    current=$(get_env_value POSTGRES_HOST 2>/dev/null || true)
    [ "$current" = "$host" ] && return 0
    _write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" POSTGRES_HOST "POSTGRES_HOST=$host" || return 1
    echo -e "  ${GREEN}✓${NC} POSTGRES_HOST=$host in .env"
}

# After the registry changed on this server: update .env and re-seed the
# dashboard (its status.json names each stack's host).
# Only what is installed here; nothing when the runtime can't be queried.
# Needs PROJECT_DIR. Usage: apply_registry_here
apply_registry_here() {
    load_config 2>/dev/null || return 0
    update_env_hosts || ui_warning "Couldn't update POSTGRES_HOST in .env"
    if [ "$(runtime_status)" != ok ]; then
        echo -e "  ${DIM}Runtime not reachable here: the dashboard wasn't refreshed.${NC}"
        return 0
    fi
    sync_status_timer
    # With the dashboard elsewhere, send it this server's status now.
    [ -z "$(dashboard_remote_host)" ] || refresh_dashboard_status
    if is_local_stack dashboard && is_stack_installed dashboard; then
        if seed_dashboard >/dev/null; then
            refresh_dashboard_status
            echo -e "  ${GREEN}✓${NC} Dashboard refreshed"
        else
            ui_warning "Couldn't refresh the dashboard: run ./scripts/update.sh → Dashboard"
        fi
    fi
}

# SSH to a registry server: no prompts, short timeout. Usage: server_ssh <name> <command>
server_ssh() {
    local name="$1"; shift
    ssh -o BatchMode=yes -o ConnectTimeout=5 \
        "${SERVER_SSH_USER[$name]}@${SERVER_ADDR[$name]}" "$@"
}

# Can each other server be reached, with a repo that has sync-servers.sh?
# Prints a line per server; returns 1 when any can't.
check_servers_reachable() {
    local name rc=0
    for name in "${SERVER_NAMES[@]}"; do
        [ "$name" = "${THIS_SERVER:-}" ] && continue
        if server_ssh "$name" "test -x ${SERVER_REPO[$name]}/scripts/sync-servers.sh" </dev/null 2>/dev/null; then
            echo -e "  ${GREEN}✓${NC} $name (${SERVER_ADDR[$name]})"
        else
            echo -e "  ${YELLOW}!${NC} $name (${SERVER_ADDR[$name]}): no SSH, or no up-to-date repo at ${SERVER_REPO[$name]}"
            rc=1
        fi
    done
    return "$rc"
}

# Copy this server's registry to every other server in it and have each one
# apply it (sync-servers.sh --receive). Servers that couldn't take it are
# recorded as REGISTRY_UNSYNCED in install-state (the menu shows them) until a
# later push reaches them. Returns 1 when any server couldn't.
push_registry() {
    local name out last
    local -a unreached=()
    load_config 2>/dev/null || true
    [ "$REGISTRY_SOURCE" = file ] || { ui_error "No server registry to copy"; return 1; }
    for name in "${SERVER_NAMES[@]}"; do
        [ "$name" = "${THIS_SERVER:-}" ] && continue
        if out=$(server_ssh "$name" \
                "cd ${SERVER_REPO[$name]} && ./scripts/sync-servers.sh --receive $name" \
                < "$AI_ENGINEERING_LAB_SERVERS" 2>&1); then
            echo -e "  ${GREEN}✓${NC} $name: $(printf '%s\n' "$out" | tail -1)"
        else
            last=$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -1)
            echo -e "  ${RED}✗${NC} $name: ${last:-no answer}"
            unreached+=("$name")
        fi
    done
    if [ ${#unreached[@]} -gt 0 ]; then
        set_state REGISTRY_UNSYNCED "${unreached[*]}"
        echo -e "  ${DIM}Run ./scripts/sync-servers.sh once they can be reached.${NC}"
        return 1
    fi
    unset_state REGISTRY_UNSYNCED
    return 0
}

# Take a registry another server sent (sync-servers.sh --receive) as server
# <name>. Refuses (and changes nothing) when it is invalid, doesn't list
# <name>, this machine is recorded as another server, or it is older than, or
# conflicts with, the registry here. Exit codes: 0 taken or already current,
# 1 invalid, 3 older, 4 conflict, 5 wrong server.
# Usage: receive_registry <file> <name>
receive_registry() {
    local file="$1" name="$2" in_serial before here_serial=0 here_ok=false
    if ! ( parse_registry "$file" >/dev/null ); then
        parse_registry "$file" 2>&1 >/dev/null | sed 's/^/Rejected: /'
        return 1
    fi
    in_serial=$(parse_registry "$file" >/dev/null 2>&1; echo "$REGISTRY_SERIAL")
    if ! ( parse_registry "$file" >/dev/null && [ -n "${SERVER_ADDR[$name]:-}" ] ); then
        echo "Rejected: '$name' isn't in this registry"
        return 1
    fi
    load_config 2>/dev/null || true
    if [ -n "${THIS_SERVER:-}" ] && [ "$THIS_SERVER" != "$name" ] && [ "${DEPLOYMENT_MODE:-}" = multi ]; then
        echo "Rejected: this machine is '$THIS_SERVER', not '$name' (wrong address?)"
        return 5
    fi
    if [ "$REGISTRY_SOURCE" = file ]; then
        here_ok=true
        here_serial="$REGISTRY_SERIAL"
    fi
    if [ "$here_ok" = true ]; then
        if [ "$in_serial" -lt "$here_serial" ]; then
            echo "Rejected: $name has a newer registry (serial $here_serial > $in_serial); run sync-servers.sh there"
            return 3
        fi
        if [ "$in_serial" -eq "$here_serial" ]; then
            if cmp -s "$file" "$AI_ENGINEERING_LAB_SERVERS"; then
                echo "already current (serial $here_serial)"
                return 0
            fi
            echo "Rejected: $name has a different registry with the same serial $here_serial (changed in two places); on the server whose list is right, run ./scripts/sync-servers.sh --force"
            return 4
        fi
    elif [ -n "$REGISTRY_ERROR" ]; then
        echo "Replacing an unreadable registry: $REGISTRY_ERROR" >&2
    fi
    install_registry "$file" || { echo "Couldn't write $AI_ENGINEERING_LAB_SERVERS"; return 1; }
    set_config_value THIS_SERVER "$name"
    unset_state REGISTRY_UNSYNCED
    apply_registry_here >&2
    echo "updated to serial $in_serial"
}

# Before changing the registry here, ask every other server for its copy. A
# server with a newer copy, or a different one with the same serial, would have
# its change overwritten by saving here, so this returns 1 and says what to do.
# Servers that can't be read are only noted: they refuse an older copy anyway.
# Sets REGISTRY_HIGHEST_SERIAL to the highest serial seen, this server's included.
check_registry_current() {
    local name tmp their rc=0
    REGISTRY_HIGHEST_SERIAL="$REGISTRY_SERIAL"
    tmp=$(mktemp) || return 1
    for name in "${SERVER_NAMES[@]}"; do
        [ "$name" = "${THIS_SERVER:-}" ] && continue
        if ! server_ssh "$name" "cd ${SERVER_REPO[$name]} && ./scripts/sync-servers.sh --print" \
                > "$tmp" 2>/dev/null </dev/null; then
            echo -e "  ${DIM}· $name: its server list can't be read now; it gets the new one later${NC}"
            continue
        fi
        [ -f "$AI_ENGINEERING_LAB_SERVERS" ] && cmp -s "$tmp" "$AI_ENGINEERING_LAB_SERVERS" && continue
        their=$(parse_registry "$tmp" >/dev/null 2>&1 && echo "$REGISTRY_SERIAL" || echo 0)
        [ "$their" -gt "$REGISTRY_HIGHEST_SERIAL" ] && REGISTRY_HIGHEST_SERIAL="$their"
        if [ "$their" -gt "$REGISTRY_SERIAL" ]; then
            echo -e "  ${RED}✗${NC} $name has a newer server list (serial $their, here $REGISTRY_SERIAL)."
            echo "    Run ./scripts/sync-servers.sh on $name, then try again here."
            rc=1
        elif [ "$their" -eq "$REGISTRY_SERIAL" ] && [ "$their" -gt 0 ]; then
            echo -e "  ${RED}✗${NC} $name has a different server list with the same serial $their (changed in two places)."
            echo "    On the server whose list is right, run ./scripts/sync-servers.sh --force."
            rc=1
        fi
    done
    rm -f "$tmp"
    return "$rc"
}

# This server's state for `servers.sh status` on another server, one fact per
# line: "serial <n>", "mode <single|multi>", "this <name>",
# "runtime <status> <runtime>" and
# "stack <stack> <running|partial|stopped|not-installed|unknown>" for each
# stack. Read-only.
server_probe() {
    local stack svc st status n_inst n_run
    local -a svcs
    load_config 2>/dev/null || true
    echo "serial ${REGISTRY_SERIAL:-0}"
    echo "mode ${DEPLOYMENT_MODE:-single}"
    echo "this ${THIS_SERVER:--}"
    status=$(runtime_status)
    echo "runtime $status ${AI_ENGINEERING_LAB_RUNTIME:--}"
    for stack in "${STACK_ORDER[@]}"; do
        if [ "$status" != ok ]; then
            echo "stack $stack unknown"
            continue
        fi
        n_inst=0 n_run=0
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do
            st=$(service_state "$svc")
            [ "$st" = not-installed ] && continue
            n_inst=$((n_inst + 1))
            [ "$st" = running ] && n_run=$((n_run + 1))
        done
        if [ "$n_inst" -eq 0 ]; then st=not-installed
        elif [ "$n_run" -eq "${#svcs[@]}" ]; then st=running
        elif [ "$n_run" -gt 0 ]; then st=partial
        else st=stopped
        fi
        echo "stack $stack $st"
    done
}

# Which stacks are installed on the other servers, asked over SSH (one probe
# per server, in parallel, a few seconds at most). Fills STACK_REMOTE[<stack>]
# with the servers that have it installed, running or not, and
# REMOTE_UNREACHABLE with the ones that didn't answer. Read-only.
declare -gA STACK_REMOTE=()
declare -gA PEER_STATE=()      # "<server>:<stack>" -> running|partial|stopped|not-installed|unknown
declare -gA PEER_ANSWERED=()   # <server> -> 1 when its probe came back
PEER_PROBED_AT=0
REMOTE_UNREACHABLE=""
probe_other_stacks() {
    STACK_REMOTE=()
    PEER_STATE=()
    PEER_ANSWERED=()
    REMOTE_UNREACHABLE=""
    local dir name k a b
    dir=$(mktemp -d) || return 0
    for name in "${SERVER_NAMES[@]}"; do
        [ "$name" = "${THIS_SERVER:-}" ] && continue
        server_ssh "$name" "cd ${SERVER_REPO[$name]} && ./scripts/servers.sh --probe" \
            </dev/null > "$dir/$name" 2>/dev/null &
        echo $! > "$dir/$name.pid"
    done
    for name in "${SERVER_NAMES[@]}"; do
        [ "$name" = "${THIS_SERVER:-}" ] && continue
        if ! wait "$(cat "$dir/$name.pid")" 2>/dev/null; then
            REMOTE_UNREACHABLE+="${REMOTE_UNREACHABLE:+, }$name"
            continue
        fi
        PEER_ANSWERED[$name]=1
        while read -r k a b; do
            [ "$k" = stack ] || continue
            PEER_STATE[$name:$a]="$b"
            case "$b" in
                running | partial | stopped) STACK_REMOTE[$a]+="${STACK_REMOTE[$a]:+, }$name" ;;
            esac
        done < "$dir/$name"
    done
    PEER_PROBED_AT=$(date +%s)
    rm -rf "$dir"
    return 0
}

# probe_other_stacks again only when the last answer is older than <seconds>
# (default 90), so redrawing the menu doesn't ask the servers every time.
peer_states_fresh() {
    local max="${1:-90}"
    [ $(( $(date +%s) - PEER_PROBED_AT )) -lt "$max" ] || probe_other_stacks
}

# Is this a multi-server setup with a server list file? (The menu's list
# changes, save_placements and servers.sh fix all need it.)
registry_multi_file() {
    [ "${DEPLOYMENT_MODE:-single}" = multi ] && [ "${REGISTRY_SOURCE:-}" = file ]
}

# Change where stacks are placed in the server list, in one write: each
# argument is <stack>=<server>, an empty server takes the stack off the list.
# Reloads the list from disk first, skips per-server stacks and entries that
# already match (nothing to change returns 0 without a word), checks that no
# other server has a newer list, saves, applies it here and copies it to the
# other servers (one that can't be reached is not a failure: push_registry
# records it). On failure returns 1 and leaves the file as it was.
# Nothing happens outside multi-server mode.
# Usage: save_placements <stack>=<server> ...
save_placements() {
    local item stack server
    local -a todo=()
    load_config 2>/dev/null || true
    registry_multi_file || return 0
    for item in "$@"; do
        stack="${item%%=*}" server="${item#*=}"
        stack_per_server "$stack" && continue
        [ "${STACK_SERVER[$stack]:-}" = "$server" ] && continue
        todo+=("$stack=$server")
    done
    [ ${#todo[@]} -gt 0 ] || return 0
    if ! check_registry_current; then
        ui_error "The server list wasn't changed"
        return 1
    fi
    for item in "${todo[@]}"; do
        stack="${item%%=*}" server="${item#*=}"
        if ! registry_place_stack "$stack" "$server"; then
            load_config 2>/dev/null || true
            ui_error "The server list wasn't changed"
            return 1
        fi
    done
    if ! write_registry; then
        load_config 2>/dev/null || true
        ui_error "Couldn't save the server list"
        return 1
    fi
    apply_registry_here || true
    push_registry || true
    return 0
}

# After stacks were removed here for good (their data deleted): take those the
# server list places on THIS server off the list, in one write. Entries for
# other servers are left alone. A failure only warns: the removal is done.
# Usage: drop_placements_here <stack>...
drop_placements_here() {
    local stack listed=""
    local -a args=()
    load_config 2>/dev/null || true
    registry_multi_file || return 0
    [ -n "${THIS_SERVER:-}" ] || return 0
    for stack in "$@"; do
        if [ "${STACK_SERVER[$stack]:-}" = "$THIS_SERVER" ]; then
            args+=("$stack=")
            listed+="${listed:+, }$stack"
        fi
    done
    [ ${#args[@]} -gt 0 ] || return 0
    if save_placements "${args[@]}"; then
        echo -e "  ${GREEN}✓${NC} Taken off the server list: $listed"
    else
        ui_warning "Removed, but the server list still has $listed on $THIS_SERVER."
        echo "    Change it with ./scripts/setup-servers.sh (menu: Set up multi-server mode)."
    fi
    return 0
}

# Put this server's own stack states in PEER_STATE (read through server_probe,
# no SSH), as placement_mismatches expects after probe_other_stacks.
record_this_server_states() {
    local k a b
    [ -n "${THIS_SERVER:-}" ] || return 0
    while read -r k a b; do
        [ "$k" = stack ] && PEER_STATE[$THIS_SERVER:$a]="$b"
    done < <(server_probe)
    PEER_ANSWERED[$THIS_SERVER]=1
}

# Where the server list and the servers' real state disagree. Reads only
# STACK_SERVER, PEER_STATE and PEER_ANSWERED (no SSH): call probe_other_stacks
# first and put this server's own states in PEER_STATE["$THIS_SERVER:<stack>"]
# with PEER_ANSWERED[$THIS_SERVER]=1. One line per placeable stack with a
# problem: "<kind> <stack> <placed server or -> <servers running it, comma-separated>"
#   fixable   runs on one server that isn't the placed one, and the list can
#             follow (placed server has none, or nothing is placed and every
#             server answered)
#   several   runs on more than one server, none confirmed as the placed one
#   duplicate the placed server has it and it also runs elsewhere
#   unknown   runs on a server it isn't placed on, but the placed server (or,
#             with none, some server) didn't answer
# Placed but installed nowhere, or only stopped elsewhere, is normal.
placement_mismatches() {
    local stack placed s st pst running n all_known
    local -a running_on
    for stack in "${PLACEABLE_STACKS[@]}"; do
        placed="${STACK_SERVER[$stack]:-}"
        running_on=() all_known=true
        for s in "${SERVER_NAMES[@]}"; do
            if [ -z "${PEER_ANSWERED[$s]:-}" ]; then
                st=unknown
            else
                st="${PEER_STATE[$s:$stack]:-unknown}"
            fi
            case "$st" in
                running | partial) running_on+=("$s") ;;
            esac
            case "$st" in
                running | partial | stopped | not-installed) ;;
                *) all_known=false ;;
            esac
        done
        n=${#running_on[@]}
        [ "$n" -gt 0 ] || continue
        running=$(IFS=,; echo "${running_on[*]}")
        if [ -n "$placed" ]; then
            if [ -z "${PEER_ANSWERED[$placed]:-}" ]; then pst=unknown
            else pst="${PEER_STATE[$placed:$stack]:-unknown}"
            fi
            case "$pst" in
                running | partial | stopped)
                    if [ "$n" -gt 1 ] || [ "${running_on[0]}" != "$placed" ]; then
                        echo "duplicate $stack $placed $running"
                    fi
                    ;;
                not-installed)
                    if [ "$n" -eq 1 ]; then echo "fixable $stack $placed $running"
                    else echo "several $stack $placed $running"
                    fi
                    ;;
                *) echo "unknown $stack $placed $running" ;;
            esac
        elif [ "$n" -gt 1 ]; then
            echo "several $stack - $running"
        elif [ "$all_known" = true ]; then
            echo "fixable $stack - $running"
        else
            echo "unknown $stack - $running"
        fi
    done
}

# Fetch the registry of another server (sync-servers.sh --print there) into
# <out>, checked. Usage: fetch_registry <ssh user> <address> <repo path> <out>
fetch_registry() {
    local user="$1" addr="$2" repo="$3" out="$4"
    if ! { registry_field_ok user "$user" && registry_field_ok addr "$addr" && registry_field_ok path "$repo"; }; then
        ui_error "Not a valid SSH user, address or repo path"
        return 1
    fi
    if ! ssh -o BatchMode=yes -o ConnectTimeout=5 "$user@$addr" \
            "cd $repo && ./scripts/sync-servers.sh --print" > "$out" </dev/null; then
        ui_error "Couldn't read the server list from $user@$addr:$repo"
        return 1
    fi
    ( parse_registry "$out" >/dev/null )
}

# ──────────────────────────────────────────────────────────────
# SSH keys between servers
# The lab's SSH calls never prompt (BatchMode), so multi-server setup
# puts the keys in place first.
# ──────────────────────────────────────────────────────────────

# Can a password or a host key question be answered here?
ssh_can_prompt() { [ -t 0 ]; }

# Make this user an SSH key when there is none (asks first).
ensure_ssh_key() {
    compgen -G "$HOME/.ssh/id_*.pub" >/dev/null && return 0
    ui_confirm "No SSH key found. Create one (ed25519, no passphrase)?" Yes || return 1
    mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh" || return 1
    ssh-keygen -t ed25519 -N '' -f "$HOME/.ssh/id_ed25519"
}

# Make key login from this machine to <user>@<address> work, copying our key
# there when it doesn't (the account's password is asked once). Returns 0 when
# it works, 1 when it was refused and couldn't be fixed, and 2 for any other
# failure (no answer), which is left to the caller's own command to report.
# Usage: ensure_ssh_access <ssh user> <address>
ensure_ssh_access() {
    local target="$1@$2" err
    local -a probe=(ssh -o BatchMode=yes -o ConnectTimeout=5 "$target" true)
    err=$("${probe[@]}" 2>&1 </dev/null) && return 0
    case "$err" in
        *"IDENTIFICATION HAS CHANGED"*)
            ui_error "The host key of $2 has changed, so SSH refuses to connect."
            echo "    If the server was reinstalled: ssh-keygen -R $2"
            return 1 ;;
        *"Permission denied"*|*"Host key verification failed"*) ;;
        *) return 2 ;;
    esac
    echo
    echo "  SSH from this machine to $target isn't set up yet."
    if ssh_can_prompt; then
        # A first connection asks to confirm the other server's fingerprint.
        if [[ "$err" == *"Host key verification failed"* ]]; then
            ssh -o ConnectTimeout=5 "$target" true || true
            "${probe[@]}" >/dev/null 2>&1 </dev/null && return 0
        fi
        if ensure_ssh_key && ui_confirm "Copy this machine's SSH key to $target (asks for its password once)?" Yes; then
            ssh-copy-id "$target" || ui_error "ssh-copy-id failed — see above."
            if "${probe[@]}" >/dev/null 2>&1 </dev/null; then
                echo -e "  ${GREEN}✓${NC} SSH to $target"
                return 0
            fi
        fi
    fi
    ui_error "No SSH key login to $target."
    echo "    On this machine: ssh-copy-id $target"
    echo "    If $2 refuses passwords, add the line from ~/.ssh/id_*.pub here"
    echo "    to ~/.ssh/authorized_keys there. A key with a passphrase needs ssh-agent."
    return 1
}

# Add the public keys on stdin to authorized_keys here. Only plain
# "type key comment" lines are taken: options from another machine never are.
authorize_keys() {
    local type key comment file="$HOME/.ssh/authorized_keys" n=0
    mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh" && touch "$file" && chmod 600 "$file" || return 1
    while read -r type key comment; do
        [[ "$type" =~ ^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521))$ ]] || continue
        [[ "$key" =~ ^[A-Za-z0-9+/]+=*$ ]] || continue
        [[ "$comment" =~ ^[A-Za-z0-9._@-]*$ ]] || comment=""
        n=$((n + 1))
        grep -qF -- "$key" "$file" && continue
        # Don't join onto a last line that has no newline.
        [ -z "$(tail -c1 "$file")" ] || echo >> "$file"
        echo "$type $key${comment:+ $comment}" >> "$file"
    done
    [ "$n" -gt 0 ]
}

# Make key login work both ways between this server and registry server <name>.
# The way back needs no password: over the connection we have, read its public
# key, authorize it here and give it our host key. Best effort: says what's
# left to do and returns 1; a server that doesn't answer is left alone.
# Usage: link_server <name>
link_server() {
    local name="$1" me="${THIS_SERVER:-}" back keys hostkeys="" f type key _ rc=0
    local my_addr my_user
    [ -n "$me" ] && [ "$name" != "$me" ] || return 0
    ssh_can_prompt || return 0
    ensure_ssh_access "${SERVER_SSH_USER[$name]}" "${SERVER_ADDR[$name]}" || rc=$?
    [ "$rc" != 2 ] || return 0
    [ "$rc" = 0 ] || return 1
    my_addr="${SERVER_ADDR[$me]}" my_user="${SERVER_SSH_USER[$me]}"
    back="ssh -o BatchMode=yes -o ConnectTimeout=5 $my_user@$my_addr true"
    server_ssh "$name" "$back" </dev/null >/dev/null 2>&1 && return 0
    echo
    echo "  $name must also reach this machine over SSH."
    ui_confirm "Let $name log in here as $my_user (adds its public key to ~/.ssh/authorized_keys)?" Yes || return 1
    # shellcheck disable=SC2016  # $HOME expands on the other server
    keys=$(server_ssh "$name" 'mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh" || exit 1
ls "$HOME"/.ssh/id_*.pub >/dev/null 2>&1 || ssh-keygen -q -t ed25519 -N "" -f "$HOME/.ssh/id_ed25519" >/dev/null || exit 1
cat "$HOME"/.ssh/id_*.pub' </dev/null) || keys=""
    authorize_keys <<< "$keys" || { ui_error "Couldn't get an SSH key from $name."; return 1; }
    for f in "${AI_ENGINEERING_LAB_SCAN_ROOT:-}"/etc/ssh/ssh_host_*_key.pub; do
        [ -r "$f" ] || continue
        read -r type key _ < "$f"
        hostkeys+="$my_addr $type $key"$'\n'
    done
    # An entry it already has for this address is left as it is.
    printf '%s' "$hostkeys" | server_ssh "$name" \
        "ssh-keygen -F $my_addr >/dev/null 2>&1 || cat >> \"\$HOME/.ssh/known_hosts\"" || true
    if server_ssh "$name" "$back" </dev/null >/dev/null 2>&1; then
        echo -e "  ${GREEN}✓${NC} SSH from $name to this machine"
        return 0
    fi
    ui_warning "$name still can't log in here. On $name run: ssh-copy-id $my_user@$my_addr"
    return 1
}

# link_server for every other server in the registry.
link_servers() {
    local name rc=0
    for name in "${SERVER_NAMES[@]}"; do
        link_server "$name" || rc=1
    done
    return "$rc"
}

# ──────────────────────────────────────────────────────────────
# Install-script helpers
# Shared by every scripts/install-<stack>.sh to avoid re-implementing
# the same prereq checks and quadlet-copy loop in each one.
# ──────────────────────────────────────────────────────────────

# Check the recorded runtime is installed and usable (Podman: lingering on;
# Docker: daemon reachable, plus lingering when rootless), then run the
# one-active-runtime preflight (runtime_preflight). Exits 1 if not.
# Usage: check_install_prereqs [stack]   (with a stack, its ports are checked too)
check_install_prereqs() {
    require_runtime
    if is_docker && ! engine compose version &>/dev/null; then
        ui_error "The docker compose plugin is missing. Run ./scripts/setup-docker.sh"
        exit 1
    fi
    ensure_runtime_running || exit 1
    if is_docker && ! engine info &>/dev/null; then
        ui_error "The Docker daemon is not reachable."
        if [ "$DOCKER_MODE" = "rootless" ]; then
            echo "    Check it: systemctl --user status docker"
        else
            echo "    Check it: sudo systemctl status docker"
        fi
        exit 1
    fi

    if { ! is_docker || [ "$DOCKER_MODE" = "rootless" ]; } \
        && ! [[ "$(loginctl show-user "$USER" 2>/dev/null)" == *Linger=yes* ]]; then
        ui_error "User lingering is not enabled."
        echo "    Run: sudo loginctl enable-linger $USER"
        exit 1
    fi
    [ -z "${1:-}" ] || check_retired_conflict "$1" || exit 1
    runtime_preflight "${1:-}"
    ensure_publish_address
}

# ──────────────────────────────────────────────────────────────
# One active runtime: boot units, conflicts, stopping and starting a runtime
# ──────────────────────────────────────────────────────────────
# Both runtimes may be installed, but only the active one (RUNTIME=) may run.
# The other one is kept stopped and disabled at boot (sleep_runtime): its
# containers would clash on ports, Docker's firewall rules break Podman's
# networking, and both restart their containers on their own at boot.
# switch-runtime.sh moves the "awake" state along with RUNTIME=.

# systemctl for a scope: _unit_ctl user|system <args...> (sudo for system
# changes only; queries never need it).
_unit_ctl() {
    local scope="$1"; shift
    if [ "$scope" = user ]; then
        systemctl --user "$@"
    else
        case "$1" in
            is-*|show|status|cat|list-*) systemctl "$@" ;;
            *) sudo systemctl "$@" ;;
        esac
    fi
}
_unit_exists() {  # _unit_exists <scope> <unit>
    [ -n "$(_unit_ctl "$1" list-unit-files --no-legend "$2" 2>/dev/null)" ]
}
_unit_enabled() {  # _unit_enabled <scope> <unit> (enabled, not just static)
    case "$(_unit_ctl "$1" is-enabled "$2" 2>/dev/null)" in
        enabled|enabled-runtime) return 0 ;;
    esac
    return 1
}
_unit_active() { _unit_ctl "$1" is-active --quiet "$2" 2>/dev/null; }

# Units that make a runtime run, "<scope> <unit>" per line. Docker follows
# its recorded mode; system podman.socket is only ever disabled, never
# enabled, by the project.
runtime_units() {
    case "$1" in
        docker)
            if [ "$(recorded_docker_mode)" = rootless ]; then
                echo "user docker.service"
            else
                printf 'system %s\n' docker.service docker.socket containerd.service
            fi ;;
        podman) printf '%s\n' "user podman.socket" "user podman-auto-update.timer" "system podman.socket" ;;
    esac
}

# Units of a runtime that are enabled at boot / running, "<scope> <unit>" per line.
runtime_enabled_units() {
    local scope unit
    while read -r scope unit; do
        _unit_enabled "$scope" "$unit" && echo "$scope $unit"
    done < <(runtime_units "$1")
    return 0
}
runtime_active_units() {
    local scope unit
    while read -r scope unit; do
        _unit_active "$scope" "$unit" && echo "$scope $unit"
    done < <(runtime_units "$1")
    return 0
}

# Podman quadlets outside the project's control start containers at boot too.
# Prints "<count> <dir>" for each quadlet dir that has container definitions.
quadlet_counts() {
    local d n
    for d in "${QUADLET_DIR:-$HOME/.config/containers/systemd}" /etc/containers/systemd; do
        [ -d "$d" ] || continue
        n=$(find "$d" -maxdepth 2 -type f \( -name '*.container' -o -name '*.pod' -o -name '*.kube' \) 2>/dev/null | wc -l)
        [ "${n// /}" -gt 0 ] && echo "${n// /} $d"
    done
    return 0
}

# Does the runtime start at boot? Docker: its daemon or socket is enabled.
# Podman: its socket/timer is enabled, or quadlets would start containers.
runtime_boot_enabled() {
    [ -n "$(runtime_enabled_units "$1")" ] && return 0
    [ "$1" = podman ] && [ -n "$(quadlet_counts)" ]
}

# Is the runtime running? Docker: its daemon. Podman (no daemon): its user
# API socket.
runtime_running() {
    case "$1" in
        docker)
            if [ "$(recorded_docker_mode)" = rootless ]; then
                _unit_active user docker.service
            else
                _unit_active system docker.service
            fi ;;
        podman) _unit_active user podman.socket ;;
        *) return 1 ;;
    esac
}

# Query a runtime directly, whichever is active and whatever DOCKER_HOST
# says, without ever prompting (rootful Docker without the docker group needs
# cached sudo). Fails when the runtime can't be queried.
# Usage: runtime_query <rt> <cli args...>
runtime_query() {
    local rt="$1" sock; shift
    runtime_installed "$rt" || return 1
    if [ "$rt" = podman ]; then
        podman "$@"
        return
    fi
    sock=/var/run/docker.sock
    [ "$(recorded_docker_mode)" = rootless ] && sock="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/docker.sock"
    [ -S "$sock" ] || return 1
    if [ -w "$sock" ]; then
        DOCKER_HOST="unix://$sock" docker "$@"
    else
        sudo -n env DOCKER_HOST="unix://$sock" docker "$@" 2>/dev/null
    fi
}

# Running container names / counts of a runtime. Empty output (names) or
# an empty count means it couldn't be queried (stopped, or needs sudo).
runtime_running_names() { runtime_query "$1" ps --format '{{.Names}}' 2>/dev/null || true; }
runtime_container_count() {
    local out
    out=$(runtime_query "$1" ps -q 2>/dev/null) || return 0
    printf '%s\n' "$out" | grep -c . || true
}
runtime_volume_count() {
    local out
    out=$(runtime_query "$1" volume ls -q 2>/dev/null) || return 0
    printf '%s\n' "$out" | grep -c . || true
}

# Command that stops a runtime and keeps it from starting at boot.
runtime_stop_hint() {
    case "$1" in
        docker)
            if [ "$(recorded_docker_mode)" = rootless ]; then
                echo "systemctl --user disable --now docker.service"
            else
                echo "sudo systemctl disable --now docker.service docker.socket containerd.service"
            fi ;;
        podman) echo "podman stop --all && systemctl --user disable --now podman.socket podman-auto-update.timer" ;;
    esac
}

# Podman's docker-compatible `docker` command, if that's what `docker` is.
# Prints what was found.
podman_docker_shim() {
    local d out
    d=$(command -v docker 2>/dev/null) || return 1
    out=$(dpkg-query -W -f='${Status}' podman-docker 2>/dev/null) || out=""
    if [[ "$out" == *"ok installed"* ]]; then
        echo "the podman-docker package is installed ($d runs Podman)"
        return 0
    fi
    out=$("$d" --version 2>/dev/null || true)
    if [[ "${out,,}" == *podman* ]]; then
        echo "$d reports \"$out\""
        return 0
    fi
    return 1
}

# A DOCKER_HOST the lab didn't set that sends docker commands somewhere other
# than Docker's own socket (e.g. Podman's). Prints it.
foreign_docker_host() {
    local h="$AI_ENGINEERING_LAB_FOREIGN_DOCKER_HOST"
    [ -n "$h" ] || return 1
    if [[ "$h" != *podman* ]] && [ "$(recorded_docker_mode)" = rootless ] \
        && [ "$h" = "unix://${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/docker.sock" ]; then
        return 1   # the rootless Docker socket, as docs/CONTAINER-RUNTIME.md suggests
    fi
    echo "$h"
}

# Warnings about an ambiguous docker command. Never fails.
runtime_conflict_warnings() {
    local s
    if s=$(podman_docker_shim); then
        ui_warning "\`docker\` is Podman's shim: $s."
        echo "    The lab never uses it, but docker commands you type go to Podman. Remove it: sudo apt-get remove podman-docker"
    fi
    if s=$(foreign_docker_host); then
        ui_warning "DOCKER_HOST is set to $s, so docker commands may reach the wrong runtime."
        echo "    Unset it (check ~/.bashrc, ~/.profile and /etc/environment); the lab sets it itself when it needs it."
    fi
    return 0
}

# Host ports a stack publishes that something else already listens on. A
# service already running on the active runtime holds its own port, so it's
# skipped. Exits 1 when a port is taken. Usage: check_stack_ports <stack>
check_stack_ports() {
    local stack="$1" svc p busy="" ports=""
    local -a svcs
    command -v ss &>/dev/null || return 0
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
    for svc in "${svcs[@]}"; do
        p=$(service_port "$svc")
        [[ "$p" =~ ^[0-9]+$ ]] || continue
        [ "$(service_state "$svc")" = running ] && continue
        if [ -n "$(ss -Hltn "sport = :$p" 2>/dev/null)" ]; then
            busy+="$p ($(service_display_name "$svc")), "
            ports+="sport = :$p or "
        fi
    done
    [ -z "$busy" ] && return 0
    ui_error "Ports the ${STACK_NAMES[$stack]} stack needs are already in use: ${busy%, }"
    echo "    See what listens on them: sudo ss -ltnp '${ports% or }'"
    echo "    If it's the other container runtime: ./scripts/runtime-status.sh"
    exit 1
}

# Preflight before installing or starting stacks (check_install_prereqs runs
# it): only the active runtime may run containers. Exits 1 when the other
# runtime runs containers or the stack's ports are taken; warns when the
# other runtime is running or starts at boot, and about an ambiguous docker
# command. switch-runtime.sh sets AI_ENGINEERING_LAB_IN_SWITCH=1, since both runtimes
# are up while it moves the stacks. Usage: runtime_preflight [stack]
runtime_preflight() {
    local stack="${1:-}" other names
    other=$(other_runtime)
    if [ -z "${AI_ENGINEERING_LAB_IN_SWITCH:-}" ] && [ -n "$other" ] && runtime_installed "$other"; then
        names=$(runtime_running_names "$other")
        if [ -n "$names" ]; then
            ui_error "Both runtimes are running containers. $(runtime_name "$other") isn't the active runtime but runs: $(echo "$names" | paste -sd' ' -)"
            echo "    Only one runtime may run at a time (port clashes, firewall conflicts, containers coming back at boot)."
            echo "    Stop it:  $(runtime_stop_hint "$other")"
            echo "    Or move the lab to $(runtime_name "$other"): ./scripts/switch-runtime.sh"
            echo "    Details:  ./scripts/runtime-status.sh"
            exit 1
        fi
        if runtime_running "$other"; then
            ui_warning "$(runtime_name "$other") is running, but $(runtime_name "$AI_ENGINEERING_LAB_RUNTIME") is the active runtime."
            echo "    Stop it: $(runtime_stop_hint "$other")"
            [ "$other" = docker ] && echo "    Docker's firewall rules can break Podman's networking until the next reboot."
        elif runtime_boot_enabled "$other"; then
            ui_warning "$(runtime_name "$other") isn't the active runtime, but starts at boot."
            echo "    Disable it: $(runtime_stop_hint "$other")"
            [ "$other" = podman ] && [ -n "$(quadlet_counts)" ] \
                && echo "    Podman quadlets outside this project also start at boot: $(quadlet_counts | awk '{print $2}' | paste -sd' ' -)"
        fi
    fi
    runtime_conflict_warnings
    if [ -n "$stack" ]; then check_stack_ports "$stack"; fi
    return 0
}

# Make sure the active runtime runs (Docker's daemon, Podman's socket). If it
# doesn't, offer to start it and enable it at boot; AI_ENGINEERING_LAB_ASSUME_YES=1 says
# yes without asking. Fails when it's declined or can't be asked.
ensure_runtime_running() {
    local rt="$AI_ENGINEERING_LAB_RUNTIME" name
    runtime_running "$rt" && return 0
    name=$(runtime_name "$rt")
    # Rootful Docker run by hand (not by systemd) is fine too.
    if is_docker && engine info &>/dev/null; then return 0; fi
    ui_warning "${name}, the active runtime, isn't running."
    if [ "${AI_ENGINEERING_LAB_ASSUME_YES:-}" = 1 ] \
        || { [ -t 0 ] && [ -z "${AI_ENGINEERING_LAB_IN_SWITCH:-}" ] && ui_confirm "Start ${name} and enable it at boot?" "Yes"; }; then
        if wake_runtime "$rt" --enable; then
            ui_success "${name} started and enabled at boot."
            return 0
        fi
        ui_error "Couldn't start ${name}."
        return 1
    fi
    ui_error "${name} isn't running. Start it, then try again:"
    echo "    $(runtime_wake_hint "$rt")"
    echo "    (or set AI_ENGINEERING_LAB_ASSUME_YES=1 to let the lab start it)"
    return 1
}

runtime_wake_hint() {
    case "$1" in
        docker)
            if [ "$(recorded_docker_mode)" = rootless ]; then
                echo "systemctl --user enable --now docker.service"
            else
                echo "sudo systemctl enable --now docker.service docker.socket containerd.service"
            fi ;;
        podman) echo "systemctl --user enable --now podman.socket podman-auto-update.timer" ;;
    esac
}

# Stop a runtime and keep it from starting at boot: disable --now the units
# that are enabled, stop the ones that only run. Records what it disabled
# (RUNTIME_DISABLED_<rt> in install-state) so wake_runtime brings back
# exactly those. Removes nothing; Podman quadlets are parked by
# switch-runtime.sh, not here. Usage: sleep_runtime <rt>
sleep_runtime() {
    local rt="$1" scope unit rec rc=0
    local -a en_user=() en_sys=() run_user=() run_sys=() disabled=() old=()
    while read -r scope unit; do
        if _unit_enabled "$scope" "$unit"; then
            if [ "$scope" = user ]; then en_user+=("$unit"); else en_sys+=("$unit"); fi
            disabled+=("$scope:$unit")
        elif _unit_active "$scope" "$unit"; then
            if [ "$scope" = user ]; then run_user+=("$unit"); else run_sys+=("$unit"); fi
        fi
    done < <(runtime_units "$rt")
    [ ${#en_user[@]} -gt 0 ] && { _unit_ctl user disable --now "${en_user[@]}" || rc=1; }
    [ ${#en_sys[@]} -gt 0 ] && { _unit_ctl system disable --now "${en_sys[@]}" || rc=1; }
    [ ${#run_user[@]} -gt 0 ] && { _unit_ctl user stop "${run_user[@]}" || rc=1; }
    [ ${#run_sys[@]} -gt 0 ] && { _unit_ctl system stop "${run_sys[@]}" || rc=1; }
    if [ ${#disabled[@]} -gt 0 ]; then
        rec=$(get_state "RUNTIME_DISABLED_${rt}" 2>/dev/null || true)
        IFS=',' read -ra old <<< "$rec"
        rec=$(printf '%s\n' "${old[@]}" "${disabled[@]}" | grep . | sort -u | paste -sd, -)
        set_state "RUNTIME_DISABLED_${rt}" "$rec"
    fi
    return "$rc"
}

# Start a runtime: the units sleep_runtime disabled, or its usual ones. With
# --enable they're also enabled at boot and the record is cleared (it's the
# active runtime now); without, it runs only until it's stopped again (for a
# check or cleanup on the inactive runtime). Sets WOKEN_UNITS to the units it
# started, for stop_woken_units. Usage: wake_runtime <rt> [--enable]
WOKEN_UNITS=()
wake_runtime() {
    local rt="$1" enable=false item scope unit rec i
    local -a items=() user_u=() sys_u=()
    [ "${2:-}" = --enable ] && enable=true
    WOKEN_UNITS=()
    rec=$(get_state "RUNTIME_DISABLED_${rt}" 2>/dev/null || true)
    if [ -n "$rec" ]; then
        IFS=',' read -ra items <<< "$rec"
    else
        while read -r scope unit; do
            [ "$rt:$scope:$unit" = "podman:system:podman.socket" ] && continue
            items+=("$scope:$unit")
        done < <(runtime_units "$rt")
    fi
    for item in "${items[@]}"; do
        scope="${item%%:*}" unit="${item#*:}"
        _unit_exists "$scope" "$unit" || continue
        _unit_active "$scope" "$unit" || WOKEN_UNITS+=("$item")
        if [ "$scope" = user ]; then user_u+=("$unit"); else sys_u+=("$unit"); fi
    done
    if [ "$enable" = true ]; then
        [ ${#user_u[@]} -gt 0 ] && { _unit_ctl user enable --now "${user_u[@]}" || return 1; }
        [ ${#sys_u[@]} -gt 0 ] && { _unit_ctl system enable --now "${sys_u[@]}" || return 1; }
        unset_state "RUNTIME_DISABLED_${rt}"
    else
        [ ${#user_u[@]} -gt 0 ] && { _unit_ctl user start "${user_u[@]}" || return 1; }
        [ ${#sys_u[@]} -gt 0 ] && { _unit_ctl system start "${sys_u[@]}" || return 1; }
    fi
    _ENGINE_SUDO=""
    # Docker's socket can take a moment to appear.
    if [ "$rt" = docker ]; then
        for i in 1 2 3 4 5 6 7 8 9 10; do
            [ "$(runtime_status_of docker)" = daemon-down ] || break
            sleep 1
        done
    fi
    return 0
}

# Stop what the last wake_runtime started (a temporary wake).
stop_woken_units() {
    local item
    for item in "${WOKEN_UNITS[@]}"; do
        _unit_ctl "${item%%:*}" stop "${item#*:}" 2>/dev/null || true
    done
    WOKEN_UNITS=()
}

# Copy every quadlet file listed in STACK_QUADLETS for a stack from
# quadlets/<stack>/ (under PROJECT_DIR) into QUADLET_DIR. Both variables
# must already be set by the calling script.
# Usage: copy_stack_quadlets "postgres"
copy_stack_quadlets() {
    local stack="$1"
    local files
    cp "$PROJECT_DIR/quadlets/shared/$AI_ENGINEERING_LAB_NETWORK.network" "$QUADLET_DIR/"
    IFS=',' read -ra files <<< "${STACK_QUADLETS[$stack]}"
    for f in "${files[@]}"; do
        cp "$PROJECT_DIR/quadlets/$stack/$f" "$QUADLET_DIR/"
        apply_image_pins "$QUADLET_DIR/$f"
        apply_publish_address "$QUADLET_DIR/$f" || return 1
    done
}

# ──────────────────────────────────────────────────────────────
# Teardown helpers
# Shared by destroy.sh and reset.sh.
# ──────────────────────────────────────────────────────────────

# After a removal failed: succeed if the object is gone anyway (it was never
# there), else name it in a warning and fail.
# Usage: _confirm_removed container|network|volume|image <name>
_confirm_removed() {
    if engine "$1" inspect "$2" &>/dev/null; then
        ui_warning "Couldn't remove $1 $2 (still in use?)"
    elif ! engine "$1" ls -q &>/dev/null; then
        ui_warning "Couldn't remove $1 $2: $(runtime_name "$AI_ENGINEERING_LAB_RUNTIME") isn't answering, so it may still be there"
    else
        return 0
    fi
    return 1
}

# Does a container other than the named ones use this image?
# Usage: _image_used_elsewhere <image id> <container name>...
_image_used_elsewhere() {
    local id="$1" listed image name
    shift
    local -a ids
    listed=$(engine ps -aq 2>/dev/null) || return 1
    [ -n "$listed" ] || return 1
    mapfile -t ids <<< "$listed"
    while read -r image name; do
        # Docker puts a / in front of container names.
        [ "$image" = "$id" ] && [[ " $* " != *" ${name#/} "* ]] && return 0
    done < <(engine container inspect -f '{{.Image}} {{.Name}}' "${ids[@]}" 2>/dev/null)
    return 1
}

# _confirm_removed for images, which stacks may share: one that another
# container uses is kept on purpose and isn't a failure.
# Usage: _confirm_image_removed <image> <the stack's container name>...
_confirm_image_removed() {
    local img="$1" id
    shift
    if id=$(engine image inspect -f '{{.Id}}' "$img" 2>/dev/null); then
        if _image_used_elsewhere "$id" "$@"; then
            echo "  Kept image $img (another container uses it)"
            return 0
        fi
    fi
    _confirm_removed image "$img"
}

# Stop a stack and remove its definitions; volumes and images stay.
remove_stack_keep_data() {
    local key="$1"
    local -a services quadlet_files config_files
    IFS=',' read -ra services <<< "${STACK_SERVICES[$key]}"
    IFS=',' read -ra quadlet_files <<< "${STACK_QUADLETS[$key]}"
    IFS=',' read -ra config_files <<< "${STACK_CONFIG_FILES[$key]:-}"

    echo "Removing ${STACK_NAMES[$key]}..."
    if is_docker; then
        if [ -d "$COMPOSE_DEPLOY_DIR/$key" ]; then
            compose_cmd "$key" down --remove-orphans 2>/dev/null || true
            rm -rf "${COMPOSE_DEPLOY_DIR:?}/$key"
        fi
    else
        local svc f
        for svc in "${services[@]}"; do
            echo "  Stopping $svc..."
            systemctl --user stop "$svc" 2>/dev/null || true
        done
        for f in "${quadlet_files[@]}" "${config_files[@]}"; do
            [ -n "$f" ] && rm -f "${QUADLET_DIR:?}/$f"
        done
        systemctl --user daemon-reload
    fi
    ui_success "${STACK_NAMES[$key]} removed. Its volumes and images are kept — install it again to pick up the data."
}

# Remove everything a stack's installer created: services, containers,
# quadlet files, copied config files, networks, volumes and images.
# Idempotent — safe to run on a stack that is partly or not installed.
# A failure doesn't stop the teardown: whatever is left is named in a warning.
# Returns 0 when it's all gone, 1 when nothing was done (declined, or no such
# stack) and 2 when something is left. Callers that handle the status turn
# `set -e` off in here, so every step that matters checks its own result.
# Usage: destroy_stack [--no-confirm] <stack_key>
destroy_stack() {
    local confirm_first=true
    if [ "${1:-}" = "--no-confirm" ]; then
        confirm_first=false
        shift
    fi

    local key="${1:-}"
    # An empty key would reach the rm -rf of the whole compose directory.
    if [ -z "$key" ] || [ -z "${STACK_NAMES[$key]:-}" ]; then
        ui_error "Unknown stack: '$key'"
        return 1
    fi
    local name="${STACK_NAMES[$key]}"
    local qdir="${QUADLET_DIR:-$HOME/.config/containers/systemd}"
    local -a services volumes quadlet_files networks images config_files
    IFS=',' read -ra services <<< "${STACK_SERVICES[$key]}"
    IFS=',' read -ra volumes <<< "${STACK_VOLUMES[$key]}"
    IFS=',' read -ra quadlet_files <<< "${STACK_QUADLETS[$key]}"
    IFS=',' read -ra networks <<< "${STACK_NETWORKS[$key]:-}"
    IFS=',' read -ra images <<< "${STACK_IMAGES[$key]}"
    IFS=',' read -ra config_files <<< "${STACK_CONFIG_FILES[$key]:-}"

    if [ "$confirm_first" = true ]; then
        echo
        echo -e "  ${RED}╔══════════════════════════════════════════════╗${NC}"
        echo -e "  ${RED}║  This will permanently delete:              ║${NC}"
        printf "  ${RED}║${NC}  Stack:    ${BOLD}%-33s${NC}${RED}║${NC}\n" "$name"
        printf "  ${RED}║${NC}  Volumes:  ${DIM}%-33s${NC}${RED}║${NC}\n" "${volumes[*]}"
        printf "  ${RED}║${NC}  Images:   ${DIM}%-33s${NC}${RED}║${NC}\n" "${images[*]}"
        echo -e "  ${RED}╚══════════════════════════════════════════════╝${NC}"
        echo
        if ! ui_confirm "Permanently delete all data for ${name}?"; then
            echo "  Aborted."
            echo
            return 1
        fi
        echo
    fi

    echo "Destroying $name..."

    local svc f vol img net ctr left=false
    local -a containers=() unstopped=()
    for svc in "${services[@]}"; do containers+=("$(svc_container "$svc")"); done

    if is_docker; then
        if [ -d "$COMPOSE_DEPLOY_DIR/$key" ]; then
            echo "  Stopping compose project $key..."
            # What it fails to remove is caught below, item by item.
            compose_cmd "$key" down --remove-orphans &>/dev/null || true
        fi
        for ctr in "${containers[@]}"; do
            engine rm -f "$ctr" &>/dev/null || _confirm_removed container "$ctr" || left=true
        done
    else
        for svc in "${services[@]}"; do
            echo "  Stopping $svc..."
            # Fails for a unit systemd doesn't know; checked after the reload.
            systemctl --user stop "$svc" 2>/dev/null || unstopped+=("$svc")
            systemctl --user disable "$svc" 2>/dev/null || true
            # Quadlet ContainerName= always matches the service name; catch any
            # container left behind outside systemd (e.g. a failed start).
            ctr=$(svc_container "$svc")
            engine rm -f "$ctr" &>/dev/null || _confirm_removed container "$ctr" || left=true
        done
    fi

    # STACK_NETWORKS holds the network names; a quadlet <name>.network has
    # NetworkName=<name>, so Podman's <name>-network.service unit uses the same.
    for net in "${networks[@]}"; do
        [ -n "$net" ] || continue
        is_docker || systemctl --user stop "${net}-network.service" 2>/dev/null || true
        if engine network inspect "$net" &>/dev/null; then
            echo "  Removing network $net..."
            engine network rm "$net" &>/dev/null || _confirm_removed network "$net" || left=true
        else
            # Not there, unless the runtime isn't answering.
            _confirm_removed network "$net" || left=true
        fi
    done

    if ! is_docker; then
        # .volume quadlets generate <name>-volume.service oneshot units.
        for f in "${quadlet_files[@]}"; do
            [[ "$f" == *.volume ]] && systemctl --user stop "${f%.volume}-volume.service" 2>/dev/null || true
        done
        for f in "${quadlet_files[@]}" "${config_files[@]}"; do
            [ -n "$f" ] || continue
            if ! rm -f "${qdir:?}/${f:?}"; then
                ui_warning "Couldn't remove file $qdir/$f"
                left=true
            fi
        done
        if ! systemctl --user daemon-reload; then
            ui_warning "systemd didn't reload, so the stack's services may still be loaded"
            left=true
        fi
        systemctl --user reset-failed 2>/dev/null || true
        for svc in "${unstopped[@]}"; do
            if systemctl --user is-active --quiet "$svc" 2>/dev/null; then
                ui_warning "Couldn't stop service $svc"
                left=true
            fi
        done
    fi

    for vol in "${volumes[@]}"; do
        echo "  Removing volume $vol..."
        engine volume rm "$vol" &>/dev/null || _confirm_removed volume "$vol" || left=true
    done

    # The compose folder goes only once its containers, networks and volumes
    # have, so the project can still be taken down after a failure.
    if is_docker && [ -d "$COMPOSE_DEPLOY_DIR/$key" ]; then
        if [ "$left" = true ]; then
            echo "  Kept $COMPOSE_DEPLOY_DIR/$key (the project isn't fully removed)"
        elif ! rm -rf "${COMPOSE_DEPLOY_DIR:?}/${key:?}"; then
            ui_warning "Couldn't remove folder $COMPOSE_DEPLOY_DIR/$key"
            left=true
        fi
    fi

    for img in "${images[@]}"; do
        echo "  Removing image $img..."
        # Never forced: the runtime keeps an image a container still uses.
        engine rmi "$img" &>/dev/null || _confirm_image_removed "$img" "${containers[@]}" || left=true
    done

    if [ "$left" = true ]; then
        ui_error "$name was not fully destroyed. Fix the cause, then remove what the warnings name."
        echo
        return 2
    fi
    echo -e "  ${GREEN}$name destroyed.${NC}"
    echo
}

# ──────────────────────────────────────────────────────────────
# Leftovers from stacks this project no longer defines
# ──────────────────────────────────────────────────────────────
# A server that ran a stack before it was dropped from the project still has
# its deployed definitions (quadlet files, or a compose project folder) and
# whatever they created. The menu, health checks and destroy_stack only know
# the stacks in STACK_ORDER, so these are found from what is deployed.
# The quadlet directory is also where users keep their own quadlets, so under
# Podman only files the lab shipped count (see lab_quadlet). The compose folders
# are in the lab's own directory, so there every unknown one counts.

# Every file in quadlets/ starts with this comment, followed by its own name.
# The name keeps a copy that's saved under another name from counting.
AI_ENGINEERING_LAB_QUADLET_MARKER="# Managed by ai-engineering-lab:"

# Quadlets of the stacks removed before that comment existed, each with the
# line(s) it shipped with ("|" between them): a file counts only under that
# name and with one of those lines. Later removals need no entry here.
_OLLAMA_LINES="Description=Ollama LLM Server (CPU)|Description=Ollama LLM Server (NVIDIA GPU)"
declare -A _AI_ENGINEERING_LAB_RETIRED_QUADLETS=(
    [jupyterhub.container]="Description=JupyterLab Notebook Server|Description=JupyterHub Multi-User Notebook Server"
    [jupyterhub.network]="NetworkName=jupyterhub"
    [jupyterhub.volume]="VolumeName=jupyterhub-data"
    [mongodb.container]="Description=MongoDB 8.0 Document Database"
    [mongodb.network]="NetworkName=mongodb"
    [mongodb.volume]="VolumeName=mongodb-data"
    [ollama-gpu.container]="$_OLLAMA_LINES"
    [ollama.network]="NetworkName=ollama"
    [ollama.volume]="VolumeName=ollama-data"
    [python.container]="Description=Python Backend Application Server"
    [python.network]="NetworkName=python"
    [python.volume]="VolumeName=python-app"
    [caddy.container]="Description=Caddy Reverse Proxy"
    [caddy.volume]="VolumeName=caddy-config"
    [nginx.container]="Description=Nginx Reverse Proxy"
    [nginx.volume]="VolumeName=nginx-config"
    [node.container]="Description=Node.js 24 Application Server"
    [node.volume]="VolumeName=node-app"
    [webserver.network]="NetworkName=webserver"
    # The definitions used before every name got the ailab- prefix.
    [postgresql.container]="Description=PostgreSQL 17 Database Server|Description=PostgreSQL 17 Database Server (pgvector, pg_stat_statements)"
    [cloudbeaver.container]="Description=CloudBeaver Web Database Browser"
    [postgresql.volume]="VolumeName=postgresql-data"
    [cloudbeaver.volume]="VolumeName=cloudbeaver-data"
    [postgresql.network]="NetworkName=postgresql"
    [pgadmin.container]="Description=pgAdmin 4 Web Interface"
    [pgadmin.volume]="VolumeName=pgadmin-data"
    [dashboard.container]="Description=AI-LAB Dashboard|Description=Homelab Dashboard"
    [dashboard.volume]="VolumeName=dashboard-app"
    [dashboard-config.volume]="VolumeName=dashboard-config"
    [dashboard.network]="NetworkName=dashboard"
    [caddy-proxy.container]="Description=Caddy TLS Reverse Proxy"
    [caddy-proxy-data.volume]="VolumeName=caddy-proxy-data"
    [caddy-proxy-config.volume]="VolumeName=caddy-proxy-config"
    [caddy-proxy.network]="NetworkName=caddy-proxy"
    [prometheus.container]="Description=Prometheus Metrics Server"
    [grafana.container]="Description=Grafana Dashboard"
    [node-exporter.container]="Description=Prometheus Node Exporter"
    [podman-exporter.container]="Description=Prometheus Podman Exporter"
    [prometheus-data.volume]="VolumeName=prometheus-data"
    [grafana-data.volume]="VolumeName=grafana-data"
    [monitoring.network]="NetworkName=monitoring"
)
unset _OLLAMA_LINES

# Did the lab ship this quadlet file?
lab_quadlet() {
    local file="$1" name line
    local -a lines
    name=$(basename "$file")
    grep -qxF -- "$AI_ENGINEERING_LAB_QUADLET_MARKER $name" "$file" && return 0
    IFS='|' read -ra lines <<< "${_AI_ENGINEERING_LAB_RETIRED_QUADLETS[$name]:-}"
    for line in "${lines[@]}"; do
        grep -qxF -- "$line" "$file" && return 0
    done
    return 1
}

# A folder under a current stack's key that still holds the definitions from
# before the ailab- prefix: none of its containers has it.
_retired_compose_dir() {
    [ -f "$1/compose.yaml" ] && grep -q '^ *container_name:' "$1/compose.yaml" \
        && ! grep -q '^ *container_name: *ailab-' "$1/compose.yaml"
}

# Stop an install that would write over, or fight for ports with, old
# definitions. Usage: check_retired_conflict <stack>
check_retired_conflict() {
    local stack="$1" def file svc port found=""
    local -a svcs
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]:-}"
    while read -r def; do
        [ -n "$def" ] || continue
        if is_docker; then
            file="$def/compose.yaml"
            [ "$(basename "$def")" = "$stack" ] && found="$def"
        else
            file="$def"
        fi
        for svc in "${svcs[@]}"; do
            port=$(service_port "$svc")
            [ -n "$port" ] || continue
            grep -qE "^(PublishPort=| *- \")([0-9.]+:)?$port:" "$file" 2>/dev/null && found="$def"
        done
    done < <(leftover_definitions)
    [ -n "$found" ] || return 0
    ui_error "An earlier version's definitions are still deployed: $found"
    echo "    Remove them first: ./scripts/reset.sh --leftovers (it offers a backup of the data)."
    return 1
}

# Deployed definitions of stacks no longer in STACK_ORDER, one path per line:
# the lab's quadlet unit files (Podman) or compose project folders (Docker).
# Filesystem only, so it's cheap enough for the menu header.
leftover_definitions() {
    if is_docker; then
        local d name
        for d in "$COMPOSE_DEPLOY_DIR"/*/; do
            [ -d "$d" ] || continue
            name=$(basename "$d")
            if [ -z "${STACK_NAMES[$name]:-}" ] || _retired_compose_dir "${d%/}"; then echo "${d%/}"; fi
        done
    else
        local qdir="${QUADLET_DIR:-$AI_ENGINEERING_LAB_SETTINGS_DIR}"
        local -A known=(["$AI_ENGINEERING_LAB_NETWORK.network"]=1)
        local stack f
        local -a files
        for stack in "${STACK_ORDER[@]}"; do
            IFS=',' read -ra files <<< "${STACK_QUADLETS[$stack]}"
            for f in "${files[@]}"; do known["$f"]=1; done
        done
        for f in "$qdir"/*.container "$qdir"/*.volume "$qdir"/*.network; do
            [ -f "$f" ] && [ -z "${known[$(basename "$f")]:-}" ] || continue
            if lab_quadlet "$f"; then echo "$f"; fi
        done
    fi
}

# First value of Key= in a quadlet file.
_quadlet_value() {
    sed -n "s/^$2=//p" "$1" | head -1
}

# The name of what a quadlet file creates.
_quadlet_resource() {
    local key name stem
    case "$1" in
        *.container) key=ContainerName ;;
        *.volume)    key=VolumeName ;;
        *.network)   key=NetworkName ;;
    esac
    name=$(_quadlet_value "$1" "$key")
    stem=$(basename "${1%.*}")
    echo "${name:-systemd-$stem}"
}

# What a quadlet file mounts from the quadlet directory, one name per line.
_quadlet_mounted_files() {
    sed -n 's/^Volume=%h\/\.config\/containers\/systemd\///p' "$1" | cut -d: -f1
}

# Fill the LEFTOVER_* arrays with what the leftover definitions created and
# still exists. Needs a reachable runtime (runtime_status = ok).
#   LEFTOVER_DEFS        quadlet files / compose folders
#   LEFTOVER_UNITS       generated systemd units (Podman)
#   LEFTOVER_CONTAINERS, LEFTOVER_NETWORKS, LEFTOVER_VOLUMES
#   LEFTOVER_FILES       config files the quadlets mounted from the quadlet dir
# Not listed: what a current stack uses, and what another quadlet defines or
# mounts from the quadlet dir.
collect_leftovers() {
    LEFTOVER_DEFS=() LEFTOVER_UNITS=() LEFTOVER_CONTAINERS=()
    LEFTOVER_NETWORKS=() LEFTOVER_VOLUMES=() LEFTOVER_FILES=() LEFTOVER_IMAGES=()
    mapfile -t LEFTOVER_DEFS < <(leftover_definitions)
    [ ${#LEFTOVER_DEFS[@]} -gt 0 ] || return 0

    local qdir="${QUADLET_DIR:-$AI_ENGINEERING_LAB_SETTINGS_DIR}"
    local -a cands_c=() cands_n=() cands_v=()
    local def stem x
    # What the current stacks use is never a leftover, installed or not, even
    # if an old definition names or mounts it.
    local -A keep_u=() keep_c=() keep_n=() keep_v=()
    keep_u["$AI_ENGINEERING_LAB_NETWORK-network.service"]=1
    keep_n["$AI_ENGINEERING_LAB_NETWORK"]=1
    local stack f
    local -a files
    for stack in "${STACK_ORDER[@]}"; do
        IFS=',' read -ra files <<< "${STACK_SERVICES[$stack]}"
        for f in "${files[@]}"; do keep_u["$f"]=1; keep_c["${f%.service}"]=1; done
        IFS=',' read -ra files <<< "${STACK_VOLUMES[$stack]:-}"
        for f in "${files[@]}"; do keep_v["$f"]=1; done
        IFS=',' read -ra files <<< "${STACK_QUADLETS[$stack]}"
        for f in "${files[@]}"; do
            case "$f" in
                *.volume)  keep_u["${f%.volume}-volume.service"]=1 ;;
                *.network) keep_u["${f%.network}-network.service"]=1 ;;
            esac
        done
        IFS=',' read -ra files <<< "${STACK_NETWORKS[$stack]:-}"
        for f in "${files[@]}"; do keep_n["$f"]=1; done
    done
    if is_docker; then
        local p label
        for def in "${LEFTOVER_DEFS[@]}"; do
            p=$(basename "$def")
            label="label=com.docker.compose.project=$p"
            mapfile -t -O "${#cands_c[@]}" cands_c < <(engine ps -a --filter "$label" --format '{{.Names}}' 2>/dev/null || true)
            mapfile -t -O "${#cands_n[@]}" cands_n < <(engine network ls --filter "$label" --format '{{.Name}}' 2>/dev/null || true)
            mapfile -t -O "${#cands_v[@]}" cands_v < <(engine volume ls -q --filter "$label" 2>/dev/null || true)
        done
    else
        # Config files the lab still uses stay, even if a leftover mounted one,
        # and so do the settings (.env, .ai-engineering-lab.conf) and any other
        # hidden file.
        local -A keep_files=()
        for stack in "${STACK_ORDER[@]}"; do
            IFS=',' read -ra files <<< "${STACK_CONFIG_FILES[$stack]:-}"
            for f in "${files[@]}"; do [ -n "$f" ] && keep_files["$f"]=1; done
        done
        # So does what the other quadlets there, such as the user's own, define,
        # and the files they mount.
        local -A leftover=()
        for def in "${LEFTOVER_DEFS[@]}"; do leftover["$def"]=1; done
        for def in "$qdir"/*.container "$qdir"/*.volume "$qdir"/*.network; do
            [ -f "$def" ] && [ -z "${leftover[$def]:-}" ] || continue
            x=$(_quadlet_resource "$def")
            case "$def" in
                *.container)
                    keep_c["$x"]=1
                    while read -r f; do
                        if [ -n "$f" ]; then keep_files["$f"]=1; fi
                    done < <(_quadlet_mounted_files "$def")
                    ;;
                *.volume)  keep_v["$x"]=1 ;;
                *.network) keep_n["$x"]=1 ;;
            esac
        done
        for def in "${LEFTOVER_DEFS[@]}"; do
            stem=$(basename "${def%.*}")
            x=$(_quadlet_resource "$def")
            case "$def" in
                *.container)
                    LEFTOVER_UNITS+=("$stem.service")
                    cands_c+=("$x")
                    while read -r x; do
                        [[ -n "$x" && "$x" != */* && "$x" != .* && -z "${keep_files[$x]:-}" && -f "$qdir/$x" ]] \
                            && LEFTOVER_FILES+=("$qdir/$x")
                    done < <(_quadlet_mounted_files "$def")
                    ;;
                *.volume)
                    LEFTOVER_UNITS+=("$stem-volume.service")
                    cands_v+=("$x")
                    ;;
                *.network)
                    LEFTOVER_UNITS+=("$stem-network.service")
                    cands_n+=("$x")
                    ;;
            esac
        done
        local -a units=("${LEFTOVER_UNITS[@]}")
        LEFTOVER_UNITS=()
        for x in "${units[@]}"; do
            [ -n "${keep_u[$x]:-}" ] || LEFTOVER_UNITS+=("$x")
        done
    fi

    local -A seen=()
    for x in "${cands_c[@]}"; do
        [ -n "$x" ] && [ -z "${seen[c:$x]:-}" ] && [ -z "${keep_c[$x]:-}" ] || continue
        seen["c:$x"]=1
        engine container inspect "$x" &>/dev/null || continue
        LEFTOVER_CONTAINERS+=("$x")
        # Named volumes the container mounts, declared in a .volume file or not.
        mapfile -t -O "${#cands_v[@]}" cands_v < <(engine container inspect "$x" \
            --format '{{range .Mounts}}{{if eq .Type "volume"}}{{println .Name}}{{end}}{{end}}' 2>/dev/null || true)
    done
    for x in "${cands_n[@]}"; do
        [ -n "$x" ] && [ -z "${seen[n:$x]:-}" ] && [ -z "${keep_n[$x]:-}" ] || continue
        seen["n:$x"]=1
        engine network inspect "$x" &>/dev/null && LEFTOVER_NETWORKS+=("$x")
    done
    for x in "${cands_v[@]}"; do
        [ -n "$x" ] && [ -z "${seen[v:$x]:-}" ] && [ -z "${keep_v[$x]:-}" ] || continue
        seen["v:$x"]=1
        engine volume inspect "$x" &>/dev/null && LEFTOVER_VOLUMES+=("$x")
    done
    # Images the old definitions name and no current stack uses.
    local -A keep_i=()
    for stack in "${STACK_ORDER[@]}"; do
        IFS=',' read -ra files <<< "${STACK_IMAGES[$stack]}"
        for f in "${files[@]}"; do keep_i["$f"]=1; done
    done
    for f in "${HELPER_IMAGES[@]}"; do keep_i["$f"]=1; done
    for def in "${LEFTOVER_DEFS[@]}"; do
        is_docker && def="$def/compose.yaml"
        [ -f "$def" ] || continue
        while read -r x; do
            [ -n "$x" ] && [ -z "${keep_i[$x]:-}" ] && [ -z "${seen[i:$x]:-}" ] || continue
            seen["i:$x"]=1
            engine image inspect "$x" &>/dev/null && LEFTOVER_IMAGES+=("$x")
        done < <(sed -n 's/^Image=//p; s/^ *image: *//p' "$def")
    done
    return 0
}

# Print the LEFTOVER_* arrays (after collect_leftovers).
print_leftovers() {
    local x
    for x in "${LEFTOVER_DEFS[@]}";       do printf "    %-15s %s\n" "Definition" "$x"; done
    for x in "${LEFTOVER_UNITS[@]}";      do printf "    %-15s %s\n" "Service" "$x"; done
    for x in "${LEFTOVER_CONTAINERS[@]}"; do printf "    %-15s %s\n" "Container" "$x"; done
    for x in "${LEFTOVER_NETWORKS[@]}";   do printf "    %-15s %s\n" "Network" "$x"; done
    for x in "${LEFTOVER_FILES[@]}";      do printf "    %-15s %s\n" "Config file" "$x"; done
    for x in "${LEFTOVER_IMAGES[@]}";     do printf "    %-15s %s\n" "Image" "$x"; done
    for x in "${LEFTOVER_VOLUMES[@]}";    do printf "    %-15s %s  ${DIM}(asked separately)${NC}\n" "Volume (data)" "$x"; done
}

# Stop and remove everything collect_leftovers found except the volumes.
remove_leftovers() {
    local x
    if is_docker; then
        for x in "${LEFTOVER_DEFS[@]}"; do
            echo "  Stopping compose project $(basename "$x")..."
            compose_cmd "$(basename "$x")" down --remove-orphans &>/dev/null || true
        done
    else
        for x in "${LEFTOVER_UNITS[@]}"; do
            systemctl --user stop "$x" 2>/dev/null || true
        done
    fi
    for x in "${LEFTOVER_CONTAINERS[@]}"; do
        echo "  Removing container $x..."
        engine rm -f "$x" &>/dev/null || true
    done
    for x in "${LEFTOVER_NETWORKS[@]}"; do
        echo "  Removing network $x..."
        engine network rm "$x" &>/dev/null || true
    done
    for x in "${LEFTOVER_DEFS[@]}" "${LEFTOVER_FILES[@]}"; do
        echo "  Removing $x"
        rm -rf "${x:?}"
    done
    if ! is_docker; then
        systemctl --user daemon-reload
        systemctl --user reset-failed 2>/dev/null || true
    fi
    for x in "${LEFTOVER_IMAGES[@]}"; do
        echo "  Removing image $x..."
        # Never forced: an image another container uses stays.
        engine rmi "$x" &>/dev/null || ui_warning "Kept image $x (still in use?)"
    done
}

# Archive every leftover volume into <backup folder>/retired-<time>/. Fails
# unless all of them were saved.
backup_leftover_volumes() {
    local dir vol
    dir="$(backup_dest)/ai-engineering-lab/retired-$(date +%Y%m%d-%H%M%S)"
    if ! mkdir -p "$dir" 2>/dev/null; then
        ui_error "Can't create $dir. Set BACKUP_DEST in .env to a folder you can write to."
        return 1
    fi
    for vol in "${LEFTOVER_VOLUMES[@]}"; do
        echo "  Backing up $vol..."
        (umask 077; engine run --rm -v "$vol:/data:ro" "$HELPER_IMAGE" tar czf - -C /data . > "$dir/$vol.tar.gz") \
            || { ui_error "Backing up $vol failed."; return 1; }
    done
    ui_success "Volumes saved in $dir"
}

# Disk use of a volume, read through a helper container that is never pulled
# for this (empty if it isn't already present).
volume_size() {
    engine run --rm --pull=never -v "$1:/v:ro" "$HELPER_IMAGE" du -sh /v 2>/dev/null | cut -f1 || true
}

# Ask about each leftover volume on its own; never delete one unasked.
# With --keep, only list them with the command to remove each by hand.
remove_leftover_volumes() {
    local keep=false
    [ "${1:-}" = "--keep" ] && keep=true
    local vol size cli
    # Runs engine once in this shell so _ENGINE_SUDO is known for the hint.
    engine volume ls -q &>/dev/null || true
    for vol in "${LEFTOVER_VOLUMES[@]}"; do
        size=$(volume_size "$vol")
        cli="podman"
        if is_docker; then
            cli="docker"
            [ "${_ENGINE_SUDO:-}" = true ] && cli="sudo docker"
        fi
        if [ "$keep" = false ] && ui_confirm "Delete volume ${vol}${size:+ ($size)}? Its data can't be recovered."; then
            if engine volume rm "$vol" &>/dev/null; then
                echo "  Removed volume $vol"
            else
                ui_warning "Couldn't remove volume $vol (still in use?)"
            fi
        else
            echo -e "  Kept volume ${BOLD}${vol}${NC}${size:+ ($size)}. To remove it later: ${cli} volume rm ${vol}"
        fi
    done
}

# ──────────────────────────────────────────────────────────────
# Validation helpers
# ──────────────────────────────────────────────────────────────

# Validate the .env file: check required vars exist and warn about default passwords
validate_env() {
    local env_file="${1:-$HOME/.config/containers/systemd/.env}"
    [ -f "$env_file" ] || return 0  # no .env file = nothing to validate

    # shellcheck disable=SC1090
    source "$env_file"

    local warnings=0

    # Check required vars are set and non-empty
    local required_vars="POSTGRES_USER POSTGRES_PASSWORD POSTGRES_DB PGADMIN_DEFAULT_EMAIL PGADMIN_DEFAULT_PASSWORD"
    for var in $required_vars; do
        if [ -z "${!var:-}" ]; then
            echo -e "  ${YELLOW}!${NC} $var is not set in .env"
            warnings=$((warnings + 1))
        fi
    done

    # Warn if passwords still use default changeme_ values
    local password_vars="POSTGRES_PASSWORD PGADMIN_DEFAULT_PASSWORD"
    for var in $password_vars; do
        if [[ "${!var:-}" == changeme_* ]]; then
            echo -e "  ${YELLOW}!${NC} $var still uses the default placeholder — change it before production use"
            warnings=$((warnings + 1))
        fi
    done

    # Warn if a .env exists in the project root (common mistake)
    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    local project_root
    project_root="$(dirname "$script_dir")"
    if [ -f "$project_root/.env" ]; then
        echo -e "  ${YELLOW}!${NC} Found .env in project root ($project_root/.env)"
        echo -e "    ${DIM}Containers only read from ~/.config/containers/systemd/.env${NC}"
        echo -e "    ${DIM}The project root .env has no effect — edit the copy in the systemd directory${NC}"
        warnings=$((warnings + 1))
    fi

    return 0
}

# ──────────────────────────────────────────────────────────────
# UI wrapper functions — use gum when available, bash fallback
# ──────────────────────────────────────────────────────────────

# Choose from a list of options. Returns the selected option on stdout.
# Usage: result=$(ui_choose "Header text" "Option 1" "Option 2" ...)
# Separator items containing only "─" are displayed but not selectable (gum only).
# Rows a gum list may use: the space under ai-engineering-lab.sh's pinned header
# (it exports AI_ENGINEERING_LAB_ROWS), else the terminal height, minus room for the
# list's own header line. A taller list would scroll the region and garble
# gum's redraw.
ui_max_height() {
    local rows="${AI_ENGINEERING_LAB_ROWS:-}"
    [[ "$rows" =~ ^[0-9]+$ ]] || rows=$(tput lines 2>/dev/null || echo 24)
    rows=$((rows - 3))
    [ "$rows" -lt 3 ] && rows=3
    echo "$rows"
}

# gum redraws a list line by line and can leave the tail of the previous, longer
# line behind after a scroll (a short entry showing the end of the long one that
# was there before). Padding every entry to one width overwrites that tail. ui_pad_all pads the named array in
# place; callers map gum's answer back to the original entry (ui_rtrim is the
# fallback).
# Usage: ui_pad_all <array name>
ui_pad_all() {
    local -n _pad_arr="$1"
    local cols w i n
    cols=$(tput cols 2>/dev/null || echo 80)
    [[ "$cols" =~ ^[0-9]+$ ]] || cols=80
    w=$((cols - 6))
    [ "$w" -gt 100 ] && w=100
    [ "$w" -lt 20 ] && w=20
    for i in "${!_pad_arr[@]}"; do
        n=$((w - ${#_pad_arr[$i]}))
        [ "$n" -gt 0 ] && _pad_arr[i]+=$(printf '%*s' "$n" '')
    done
}

# Usage: ui_rtrim <text>   (prints it without trailing whitespace)
ui_rtrim() {
    local t="$1"
    printf '%s' "${t%"${t##*[![:space:]]}"}"
}

ui_choose() {
    local header="$1"
    shift
    local options=("$@")

    if [ "$HAS_GUM" = true ]; then
        local h=$(( ${#options[@]} + 2 )) max
        max=$(ui_max_height)
        [ "$h" -gt "$max" ] && h=$max
        # Short lists are picked with the arrow keys (no typing); only long
        # ones get gum's type-to-filter box.
        local -a padded=("${options[@]}")
        local out
        ui_pad_all padded
        if [ "${#options[@]}" -le 12 ]; then
            out=$(printf '%s\n' "${padded[@]}" | gum choose --header="$header" --header.foreground="111" --limit=1 --height="$h") || return 1
        else
            out=$(printf '%s\n' "${padded[@]}" | gum filter --header="$header" --header.foreground="111" --limit=1 --height="$h") || return 1
        fi
        # Hand back the original text (an option may itself end in a space).
        local k
        for k in "${!padded[@]}"; do
            if [ "${padded[$k]}" = "$out" ]; then printf '%s\n' "${options[$k]}"; return 0; fi
        done
        ui_rtrim "$out"; echo
    else
        # Fallback: numbered menu (read from /dev/tty so it works inside $(...))
        echo -e "  ${BOLD}${header}${NC}" >&2
        echo >&2
        local j=1
        local valid_options=()
        for opt in "${options[@]}"; do
            if [[ "$opt" == *─* ]]; then
                continue  # skip separators
            fi
            echo -e "    ${CYAN}$j${NC}) $opt" >&2
            valid_options+=("$opt")
            (( j++ ))
        done
        echo -e "    ${DIM}q) Cancel${NC}" >&2
        echo >&2
        local choice
        read -rp "  Choose: " choice </dev/tty
        case "$choice" in
            q|Q) return 1 ;;
            *)
                if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le ${#valid_options[@]} ]; then
                    echo "${valid_options[$((choice - 1))]}"
                else
                    echo "Invalid choice." >&2
                    return 1
                fi
                ;;
        esac
    fi
}

# Confirm yes/no. Returns 0 for yes, 1 for no.
# Usage: if ui_confirm "Delete everything?"; then ...
ui_confirm() {
    local prompt="$1"
    local default="${2:-No}"  # "Yes" or "No"

    if [ "$HAS_GUM" = true ]; then
        if [ "$default" = "Yes" ]; then
            gum confirm "$prompt" --default=yes
        else
            gum confirm "$prompt" --default=no
        fi
    else
        local yn_hint="(y/N)"
        [ "$default" = "Yes" ] && yn_hint="(Y/n)"
        local answer
        read -rp "  $prompt $yn_hint " answer >&2
        case "$answer" in
            [Yy]*) return 0 ;;
            [Nn]*) return 1 ;;
            "") [ "$default" = "Yes" ] && return 0 || return 1 ;;
            *) return 1 ;;
        esac
    fi
}

# Show a spinner while running a command.
# Usage: ui_spin "Pulling images..." podman pull library/caddy:2.11.2-alpine
ui_spin() {
    local title="$1"
    shift

    if [ "$HAS_GUM" = true ]; then
        gum spin --spinner dot --title "$title" -- "$@"
    else
        echo -e "  ${DIM}${title}${NC}" >&2
        "$@"
    fi
}

# Text input with prompt and optional default/placeholder.
# Usage: result=$(ui_input "Server name" "localhost")
ui_input() {
    local prompt="$1"
    local default="${2:-}"

    if [ "$HAS_GUM" = true ]; then
        if [ -n "$default" ]; then
            gum input --prompt="$prompt: " --value="$default"
        else
            gum input --prompt="$prompt: "
        fi
    else
        local result
        if [ -n "$default" ]; then
            read -rp "  $prompt [$default]: " result </dev/tty
            echo "${result:-$default}"
        else
            read -rp "  $prompt: " result </dev/tty
            echo "$result"
        fi
    fi
}

# Styled header box.
# Usage: ui_header "AI-LAB — Backup"
ui_header() {
    local title="$1"

    if [ "$HAS_GUM" = true ]; then
        gum style --border rounded --border-foreground "111" --foreground "252" \
            --padding "0 2" --margin "1 0" "$title"
    else
        echo
        echo -e "  ${BLUE}=== ${title} ===${NC}"
        echo
    fi
}

# Styled separator line.
ui_separator() {
    if [ "$HAS_GUM" = true ]; then
        gum style --foreground "111" "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    else
        echo -e "  ${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    fi
}

# Print success message.
ui_success() { echo -e "  ${GREEN}✓${NC} $1"; }

# Print a marked message to stderr. The color variables above follow stdout, so
# drop the color here when stderr isn't a terminal. Usage: _ui_stderr <color> <mark> <text>
_ui_stderr() {
    if [ -t 2 ]; then
        echo -e "  ${1}${2}${NC} $3" >&2
    else
        echo -e "  ${2} $3" >&2
    fi
    return 0
}

# Print warning message (stderr).
ui_warning() { _ui_stderr "$YELLOW" "!" "$1"; }

# Print error message (stderr).
ui_error() { _ui_stderr "$RED" "✗" "$1"; }

# Print a section header.
ui_section() { echo -e "  ${BOLD}$1${NC}"; }

# Pause and wait for Enter before continuing.
# Waits in 1-second slices so ai-engineering-lab.sh can repaint its header on a resize.
ui_pause() {
    echo
    echo -e "  ${DIM}Press Enter to continue...${NC}"
    local rc line
    while true; do
        rc=0
        read -r -t 1 line || rc=$?
        [ "$rc" -gt 128 ] || break
    done
}

# Return a colored tag for menu display: [this server] or [servername]
stack_marker() {
    local stack="$1"
    load_config 2>/dev/null || return

    if [ "${DEPLOYMENT_MODE:-single}" = "single" ]; then
        return  # no markers needed in single-server mode
    fi

    if is_local_stack "$stack"; then
        echo -e " ${GREEN}[this server]${NC}"
    elif [ -n "${STACK_SERVER[$stack]:-}" ]; then
        echo -e " ${CYAN}[${STACK_SERVER[$stack]}]${NC}"
    fi
}
