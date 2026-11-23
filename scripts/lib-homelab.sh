#!/usr/bin/env bash
# lib-homelab.sh — Shared helper functions and stack data for homelab-containers
# Source this file from all scripts in scripts/.
# Its data arrays are read by the scripts that source it, not here.
# shellcheck disable=SC2034

HOMELAB_CONF="${HOMELAB_CONF:-$HOME/.config/containers/systemd/.homelab.conf}"

# .env and .homelab.conf live in the Podman quadlet dir for historical reasons.
# Docker reuses the same files (symlinked into each compose project dir).
HOMELAB_SETTINGS_DIR="$HOME/.config/containers/systemd"
HOMELAB_ENV_FILE="$HOMELAB_SETTINGS_DIR/.env"

# Where Docker compose projects are deployed (one subdir per stack).
COMPOSE_DEPLOY_DIR="${COMPOSE_DEPLOY_DIR:-$HOME/.config/homelab/compose}"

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

# HOMELAB_NO_GUM=1 forces the plain numbered menus.
HAS_GUM=false
if [ -z "${HOMELAB_NO_GUM:-}" ] && command -v gum &>/dev/null; then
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

STACK_ORDER=("postgresql" "webserver" "mongodb" "ollama" "jupyterhub" "python" "dashboard" "caddy-proxy" "monitoring")

declare -A STACK_NAMES=(
    [postgresql]="PostgreSQL + pgAdmin"
    [webserver]="Web Server (Caddy + Node.js)"
    [mongodb]="MongoDB"
    [ollama]="Ollama"
    [jupyterhub]="JupyterHub"
    [python]="Python Backend"
    [dashboard]="Dashboard"
    [caddy-proxy]="Caddy Proxy (TLS)"
    [monitoring]="Monitoring (Prometheus + Grafana)"
)

declare -A STACK_DESCRIPTIONS=(
    [postgresql]="Database + admin UI"
    [webserver]="Reverse proxy + Node.js app"
    [mongodb]="Document database"
    [ollama]="Local LLM inference"
    [jupyterhub]="Jupyter notebooks"
    [python]="FastAPI/Flask/Django backend"
    [dashboard]="Service overview page"
    [caddy-proxy]="TLS reverse proxy"
    [monitoring]="Metrics + dashboards"
)

declare -A STACK_SERVICES=(
    [postgresql]="postgresql.service,pgadmin.service"
    [webserver]="caddy.service,node.service"
    [mongodb]="mongodb.service"
    [ollama]="ollama.service"
    [jupyterhub]="jupyterhub.service"
    [python]="python.service"
    [dashboard]="dashboard.service"
    [caddy-proxy]="caddy-proxy.service"
    [monitoring]="prometheus.service,grafana.service,node-exporter.service,podman-exporter.service"
)

declare -A STACK_QUADLETS=(
    [postgresql]="postgresql.container,pgadmin.container,postgresql.volume,pgadmin.volume,postgresql.network"
    [webserver]="caddy.container,node.container,caddy.volume,node.volume,webserver.network"
    [mongodb]="mongodb.container,mongodb.volume,mongodb.network"
    [ollama]="ollama.container,ollama.volume,ollama.network"
    [jupyterhub]="jupyterhub.container,jupyterhub.volume,jupyterhub.network"
    [python]="python.container,python.volume,python.network"
    [dashboard]="dashboard.container,dashboard.volume,dashboard-config.volume,dashboard.network"
    [caddy-proxy]="caddy-proxy.container,caddy-proxy-data.volume,caddy-proxy-config.volume,caddy-proxy.network"
    [monitoring]="prometheus.container,node-exporter.container,podman-exporter.container,grafana.container,prometheus-data.volume,grafana-data.volume,monitoring.network"
)

declare -A STACK_VOLUMES=(
    [postgresql]="postgresql-data,pgadmin-data"
    [webserver]="caddy-config,node-app"
    [mongodb]="mongodb-data"
    [ollama]="ollama-data"
    [jupyterhub]="jupyterhub-data"
    [python]="python-app"
    [dashboard]="dashboard-app,dashboard-config"
    [caddy-proxy]="caddy-proxy-data,caddy-proxy-config"
    [monitoring]="prometheus-data,grafana-data"
)

declare -A STACK_IMAGES=(
    [postgresql]="docker.io/library/postgres:17,docker.io/dpage/pgadmin4:9.12"
    [webserver]="docker.io/library/caddy:2.11.2-alpine,docker.io/library/node:24-alpine3.23"
    [mongodb]="docker.io/library/mongo:8.0"
    [ollama]="docker.io/ollama/ollama:0.17.7"
    [jupyterhub]="localhost/jupyterhub-homelab:latest"
    [python]="docker.io/library/python:3.13.12-slim"
    [dashboard]="docker.io/library/caddy:2.11.2-alpine"
    [caddy-proxy]="docker.io/library/caddy:2.11.2-alpine"
    [monitoring]="docker.io/prom/prometheus:v3.3.0,docker.io/prom/node-exporter:v1.9.0,quay.io/navidys/prometheus-podman-exporter:v1.14.1,docker.io/grafana/grafana:11.6.0"
)

# Config files an install script copies into ~/.config/containers/systemd/
# (beyond the quadlets themselves). Removed by destroy_stack. Stacks that seed
# their config into a volume instead (dashboard, caddy-proxy, webserver) have
# no entry here.
declare -A STACK_CONFIG_FILES=(
    [mongodb]="mongod.conf"
    [jupyterhub]="jupyterlab_config.py"
    [monitoring]="prometheus.yml,grafana-datasource.yml,grafana-dashboards.yml"
)

# Helper images pulled by install scripts (not by any quadlet) for one-shot
# volume seeding. Removed by reset.sh.
HELPER_IMAGES=("docker.io/library/alpine:latest")

declare -A STACK_SCRIPTS=(
    [postgresql]="install-postgresql.sh"
    [webserver]="install-webserver.sh"
    [mongodb]="install-mongodb.sh"
    [ollama]="install-ollama.sh"
    [jupyterhub]="install-jupyterhub.sh"
    [python]="install-python.sh"
    [dashboard]="install-dashboard.sh"
    [caddy-proxy]="install-caddy-proxy.sh"
    [monitoring]="install-monitoring.sh"
)

# Service-level data: display name, port, protocol per service
# Format: "DisplayName:port:protocol" (port empty = internal only)
declare -A SERVICE_INFO=(
    [postgresql.service]="PostgreSQL:5432:tcp"
    [pgadmin.service]="pgAdmin:5050:http"
    [caddy.service]="Caddy:8080:http"
    [node.service]="Node.js::none"
    [mongodb.service]="MongoDB:27017:tcp"
    [ollama.service]="Ollama:11434:http"
    [jupyterhub.service]="JupyterHub:8000:http"
    [python.service]="Python:8100:http"
    [dashboard.service]="Dashboard:8090:http"
    [caddy-proxy.service]="Caddy Proxy:8443:tcp"
    [prometheus.service]="Prometheus:9090:http"
    [grafana.service]="Grafana:3000:http"
    [node-exporter.service]="Node Exporter::none"
    [podman-exporter.service]="Podman Exporter::none"
    [cadvisor.service]="cAdvisor::none"
)

# UFW port rules per service
declare -A SERVICE_UFW_PORTS=(
    [postgresql.service]="5432/tcp"
    [pgadmin.service]="5050/tcp"
    [caddy.service]="8080/tcp"
    [mongodb.service]="27017/tcp"
    [ollama.service]="11434/tcp"
    [jupyterhub.service]="8000/tcp"
    [python.service]="8100/tcp"
    [dashboard.service]="8090/tcp"
    [caddy-proxy.service]="8443/tcp"
    [grafana.service]="3000/tcp"
    [prometheus.service]="9090/tcp"
)

# ──────────────────────────────────────────────────────────────
# Container runtime (podman | docker)
#
# One runtime per server, chosen once during setup and recorded as RUNTIME=
# in .homelab.conf (setup-podman.sh / setup-docker.sh write it through
# choose_runtime). That record is the only source of truth: nothing guesses
# it from what's installed, and nothing here switches it. Until setup runs,
# HOMELAB_RUNTIME is empty. To change runtimes: Uninstall / Reset, uninstall
# the runtime (which clears RUNTIME=), then run setup again.
#
# Podman stacks are quadlets run by systemd --user. Docker stacks are compose
# projects (compose/<stack>/) named after the stack, with the same container,
# volume and network names, so backups and the STACK_* arrays work for both.
# A "service" (e.g. postgresql.service) is a systemd unit under Podman and the
# container of the same stem under Docker.
# ──────────────────────────────────────────────────────────────

# Read KEY=value from .homelab.conf without sourcing the whole file.
get_config_value() {
    local key="$1"
    [ -f "$HOMELAB_CONF" ] || return 1
    local line
    line=$(grep -E "^${key}=" "$HOMELAB_CONF" 2>/dev/null | tail -1) || return 1
    [ -n "$line" ] || return 1
    line="${line#*=}"
    line="${line%\"}"; line="${line#\"}"
    echo "$line"
}

# Set (or add) KEY="value" in .homelab.conf, creating the file if needed.
set_config_value() {
    local key="$1" value="$2"
    mkdir -p "$(dirname "$HOMELAB_CONF")"
    touch "$HOMELAB_CONF"
    if grep -qE "^${key}=" "$HOMELAB_CONF"; then
        sed -i "s|^${key}=.*|${key}=\"${value}\"|" "$HOMELAB_CONF"
    else
        echo "${key}=\"${value}\"" >> "$HOMELAB_CONF"
    fi
}

# Remove KEY from .homelab.conf (no-op if absent).
unset_config_value() {
    [ -f "$HOMELAB_CONF" ] || return 0
    sed -i "/^${1}=/d" "$HOMELAB_CONF"
}

# Write the recorded runtime back to .homelab.conf. Call after any code that
# rewrites the whole file (setup-servers.sh, migrate.sh). Records nothing
# before setup has chosen a runtime.
save_runtime_config() {
    runtime_chosen || return 0
    set_config_value RUNTIME "$HOMELAB_RUNTIME"
    if is_docker; then
        set_config_value DOCKER_MODE "$DOCKER_MODE"
    fi
}

_saved_runtime() {
    local rt
    rt=$(get_config_value RUNTIME 2>/dev/null || true)
    case "$rt" in
        podman|docker) echo "$rt" ;;
    esac
}

HOMELAB_RUNTIME="$(_saved_runtime)"
DOCKER_MODE="$(get_config_value DOCKER_MODE 2>/dev/null || true)"
case "$DOCKER_MODE" in rootful|rootless) ;; *) DOCKER_MODE=rootful ;; esac

# Has setup chosen this project's runtime?
runtime_chosen() { [ -n "$HOMELAB_RUNTIME" ]; }
is_docker() { [ "$HOMELAB_RUNTIME" = "docker" ]; }

# Display name: runtime_name podman → Podman
runtime_name() { case "$1" in docker) echo "Docker" ;; podman) echo "Podman" ;; *) echo "${1^}" ;; esac; }

# The runtime that isn't this project's (empty before setup).
other_runtime() {
    case "$HOMELAB_RUNTIME" in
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
    local ver
    ver=$(runtime_version "$HOMELAB_RUNTIME")
    if is_docker; then
        echo "Docker ${ver:-not installed} (${DOCKER_MODE})"
    else
        echo "Podman ${ver:-not installed}"
    fi
}

# Podman's monitoring definitions, kept so apply_runtime_settings can
# restore them.
_PODMAN_MONITORING_SERVICES="${STACK_SERVICES[monitoring]}"
_PODMAN_MONITORING_IMAGES="${STACK_IMAGES[monitoring]}"
_HOMELAB_DOCKER_HOST=""

# Everything that depends on HOMELAB_RUNTIME / DOCKER_MODE. Runs when the
# library loads and again from choose_runtime during setup.
apply_runtime_settings() {
    _ENGINE_SUDO=""

    # Rootless Docker listens on a per-user socket and keeps its data under
    # the user's home; point the CLI (and cAdvisor in compose/monitoring) at
    # them. Rootful Docker must not see these: compose falls back to the
    # system socket and data dir when they're unset.
    if is_docker && [ "$DOCKER_MODE" = "rootless" ]; then
        export HOMELAB_DOCKER_SOCK="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/docker.sock"
        export HOMELAB_DOCKER_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/docker"
        if [ -z "${DOCKER_HOST:-}" ]; then
            _HOMELAB_DOCKER_HOST="unix://$HOMELAB_DOCKER_SOCK"
            export DOCKER_HOST="$_HOMELAB_DOCKER_HOST"
        fi
    else
        unset HOMELAB_DOCKER_SOCK HOMELAB_DOCKER_ROOT
        if [ -n "$_HOMELAB_DOCKER_HOST" ] && [ "${DOCKER_HOST:-}" = "$_HOMELAB_DOCKER_HOST" ]; then
            unset DOCKER_HOST
            _HOMELAB_DOCKER_HOST=""
        fi
    fi

    # Docker overrides: podman-exporter talks to the Podman socket, so Docker
    # uses cAdvisor for container metrics instead.
    if is_docker; then
        STACK_SERVICES[monitoring]="prometheus.service,grafana.service,node-exporter.service,cadvisor.service"
        STACK_IMAGES[monitoring]="docker.io/prom/prometheus:v3.3.0,docker.io/prom/node-exporter:v1.9.0,gcr.io/cadvisor/cadvisor:v0.52.1,docker.io/grafana/grafana:11.6.0"
    else
        STACK_SERVICES[monitoring]="$_PODMAN_MONITORING_SERVICES"
        STACK_IMAGES[monitoring]="$_PODMAN_MONITORING_IMAGES"
    fi
}
apply_runtime_settings

# How to start over with a different runtime (shown wherever a switch is refused).
RUNTIME_START_OVER_HINT="To use a different runtime: ./homelab.sh → Uninstall / Reset, then Container runtime → Uninstall runtime, then set up again."

# Stop a setup script that would set up a runtime other than the recorded
# one. Usage: refuse_other_runtime podman|docker [rootful|rootless]
refuse_other_runtime() {
    local rt="$1" mode="${2:-}"
    runtime_chosen || return 0
    if [ "$rt" != "$HOMELAB_RUNTIME" ]; then
        ui_error "This project uses $(runtime_name "$HOMELAB_RUNTIME") (RUNTIME=${HOMELAB_RUNTIME} in $HOMELAB_CONF)."
        echo "    A server runs one runtime, chosen once at setup; $(runtime_name "$rt") isn't set up or used."
        echo "    $RUNTIME_START_OVER_HINT"
        exit 1
    fi
    if [ "$rt" = docker ] && [ -n "$mode" ] && [ "$mode" != "$DOCKER_MODE" ]; then
        ui_error "Docker is set up here as ${DOCKER_MODE}; changing to ${mode} means starting over."
        echo "    $RUNTIME_START_OVER_HINT"
        exit 1
    fi
}

# Record the runtime setup just installed as this project's runtime. Only the
# setup scripts call this, once; it refuses to replace a different choice.
# Usage: choose_runtime podman|docker [rootful|rootless]
choose_runtime() {
    refuse_other_runtime "$@"
    HOMELAB_RUNTIME="$1"
    [ "$1" = docker ] && DOCKER_MODE="${2:-$DOCKER_MODE}"
    save_runtime_config
    apply_runtime_settings
}

# Re-read the recorded runtime, e.g. after a setup script (a child process)
# recorded it. Reads the record; never picks a runtime itself.
reload_runtime_config() {
    HOMELAB_RUNTIME="$(_saved_runtime)"
    DOCKER_MODE="$(get_config_value DOCKER_MODE 2>/dev/null || true)"
    case "$DOCKER_MODE" in rootful|rootless) ;; *) DOCKER_MODE=rootful ;; esac
    apply_runtime_settings
}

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
    runtime_installed "$HOMELAB_RUNTIME" || { echo "missing"; return; }
    if is_docker; then
        if [ "$DOCKER_MODE" = "rootless" ]; then
            [ -S "${HOMELAB_DOCKER_SOCK:-}" ] || { echo "daemon-down"; return; }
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
        echo "Set one up: ./homelab.sh → Container runtime → Set up runtime (or ./scripts/setup-podman.sh / setup-docker.sh)."
        return
    fi
    runtime_installed "$HOMELAB_RUNTIME" && return 0
    name=$(runtime_name "$HOMELAB_RUNTIME")
    other=$(other_runtime)
    if runtime_installed "$other"; then
        echo "${name} is this project's runtime (RUNTIME=${HOMELAB_RUNTIME}), but only $(runtime_name "$other") is installed."
    else
        echo "${name} is this project's runtime (RUNTIME=${HOMELAB_RUNTIME}), but it isn't installed."
    fi
    echo "Reinstall it: ./scripts/setup-${HOMELAB_RUNTIME}.sh — or start over: ./scripts/uninstall-runtime.sh clears the record, then set up again."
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
        echo "    Set one up first: ./homelab.sh → Container runtime → Set up runtime."
        exit 0
    fi
    require_runtime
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

# Directory a stack's config files (mongod.conf, prometheus.yml, ...) go in.
stack_config_dir() {
    if is_docker; then
        echo "$COMPOSE_DEPLOY_DIR/$1"
    else
        echo "$HOMELAB_SETTINGS_DIR"
    fi
}

# Container name behind a service: postgresql.service -> postgresql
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

# -f flags for a deployed compose project (compose.yaml plus any overrides
# recorded in .compose-files, e.g. ollama's compose.gpu.yaml).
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

# docker compose for a deployed stack: compose_cmd <stack> up -d ...
compose_cmd() {
    local stack="$1"; shift
    local -a fargs
    mapfile -t fargs < <(_compose_file_args "$stack")
    engine compose -p "$stack" --project-directory "$COMPOSE_DEPLOY_DIR/$stack" "${fargs[@]}" "$@"
}

# Record extra compose override files for a stack (after stage_stack).
# Usage: set_compose_overrides ollama compose.gpu.yaml
set_compose_overrides() {
    local stack="$1"; shift
    printf '%s\n' compose.yaml "$@" > "$COMPOSE_DEPLOY_DIR/$stack/.compose-files"
}

# Copy a stack's definition files into place without starting anything.
#   Podman: quadlets -> ~/.config/containers/systemd/
#   Docker: compose/<stack>/*.yaml -> ~/.config/homelab/compose/<stack>/
# Needs PROJECT_DIR (and QUADLET_DIR for Podman) set by the caller.
stage_stack() {
    local stack="$1"
    if is_docker; then
        local dir="$COMPOSE_DEPLOY_DIR/$stack"
        mkdir -p "$dir"
        cp "$PROJECT_DIR/compose/$stack/"*.yaml "$dir/"
        # Compose reads .env in the project dir for ${VAR} interpolation, and
        # the compose files use it as env_file too.
        ln -sfn "$HOMELAB_ENV_FILE" "$dir/.env"
        [ -f "$dir/.compose-files" ] || echo "compose.yaml" > "$dir/.compose-files"
    else
        mkdir -p "$QUADLET_DIR"
        copy_stack_quadlets "$stack"
    fi
}

# Start (or recreate after a change) every service in a staged stack.
start_stack() {
    local stack="$1"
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

# Print how to check on a stack's services after install.
print_status_hint() {
    local stack="$1"
    local svc
    local -a svcs
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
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
HOMELAB_STATE_FILE="${HOMELAB_STATE_FILE:-$HOME/.config/homelab/install-state}"
get_state() {
    [ -f "$HOMELAB_STATE_FILE" ] || return 1
    local line
    line=$(grep -E "^${1}=" "$HOMELAB_STATE_FILE" 2>/dev/null | tail -1) || return 1
    [ -n "$line" ] || return 1
    echo "${line#*=}"
}
set_state() {
    mkdir -p "$(dirname "$HOMELAB_STATE_FILE")"
    touch "$HOMELAB_STATE_FILE"
    if grep -qE "^${1}=" "$HOMELAB_STATE_FILE"; then
        sed -i "s|^${1}=.*|${1}=${2}|" "$HOMELAB_STATE_FILE"
    else
        echo "${1}=${2}" >> "$HOMELAB_STATE_FILE"
    fi
}
unset_state() {
    [ -f "$HOMELAB_STATE_FILE" ] || return 0
    sed -i "/^${1}=/d" "$HOMELAB_STATE_FILE"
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
    local pkg
    for pkg in "$@"; do
        if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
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
        if echo ",${STACK_SERVICES[$stack]}," | grep -q ",$svc,"; then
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
# ──────────────────────────────────────────────────────────────

# Load the homelab config file into the current shell
load_config() {
    if [ -f "$HOMELAB_CONF" ]; then
        # shellcheck disable=SC1090
        source "$HOMELAB_CONF"
        return 0
    fi
    return 1
}

# Check if a stack is assigned to THIS server (returns 0 = yes, 1 = no)
is_local_stack() {
    local stack="$1"
    load_config 2>/dev/null || return 0  # no config = treat everything as local

    if [ "${DEPLOYMENT_MODE:-single}" = "single" ]; then
        return 0  # single-server: everything is local
    fi

    local i
    for (( i=1; i<=SERVER_COUNT; i++ )); do
        local name_var="SERVER_${i}_NAME"
        local stacks_var="SERVER_${i}_STACKS"
        if [ "${!name_var}" = "${THIS_SERVER}" ]; then
            if echo ",${!stacks_var}," | grep -q ",${stack},"; then
                return 0
            fi
        fi
    done
    return 1
}

# Get the IP/host of the server running a given stack (falls back to localhost)
get_stack_host() {
    local stack="$1"
    load_config 2>/dev/null || { echo "localhost"; return; }

    local i
    for (( i=1; i<=SERVER_COUNT; i++ )); do
        local stacks_var="SERVER_${i}_STACKS"
        local ip_var="SERVER_${i}_IP"
        if echo ",${!stacks_var}," | grep -q ",${stack},"; then
            echo "${!ip_var}"
            return
        fi
    done
    echo "localhost"
}

# Print a warning if the user is installing a stack not assigned to this server
check_server_hint() {
    local stack="$1"
    load_config 2>/dev/null || return 0

    if [ "${DEPLOYMENT_MODE:-single}" = "single" ]; then
        return 0
    fi

    if ! is_local_stack "$stack"; then
        local target_host
        target_host=$(get_stack_host "$stack")
        echo -e "${YELLOW}Note:${NC} The '$stack' stack is assigned to ${target_host}, not this server."
        echo "      You can still install it here, but your config says it belongs elsewhere."
        echo
    fi
}

# ──────────────────────────────────────────────────────────────
# Install-script helpers
# Shared by every scripts/install-<stack>.sh to avoid re-implementing
# the same prereq checks and quadlet-copy loop in each one.
# ──────────────────────────────────────────────────────────────

# Check the recorded runtime is installed and usable (Podman: lingering on;
# Docker: daemon reachable, plus lingering when rootless). Exits 1 if not.
check_install_prereqs() {
    require_runtime
    if is_docker; then
        if ! engine compose version &>/dev/null; then
            ui_error "The docker compose plugin is missing. Run ./scripts/setup-docker.sh"
            exit 1
        fi
        if ! engine info &>/dev/null; then
            ui_error "The Docker daemon is not reachable."
            if [ "$DOCKER_MODE" = "rootless" ]; then
                echo "    Run: systemctl --user start docker"
            else
                echo "    Run: sudo systemctl start docker"
            fi
            exit 1
        fi
        [ "$DOCKER_MODE" = "rootless" ] || return 0
    fi

    if ! loginctl show-user "$USER" 2>/dev/null | grep -q "Linger=yes"; then
        ui_error "User lingering is not enabled."
        echo "    Run: sudo loginctl enable-linger $USER"
        exit 1
    fi
}

# Copy every quadlet file listed in STACK_QUADLETS for a stack from
# quadlets/<stack>/ (under PROJECT_DIR) into QUADLET_DIR. Both variables
# must already be set by the calling script.
# Usage: copy_stack_quadlets "mongodb"
copy_stack_quadlets() {
    local stack="$1"
    local files
    IFS=',' read -ra files <<< "${STACK_QUADLETS[$stack]}"
    for f in "${files[@]}"; do
        cp "$PROJECT_DIR/quadlets/$stack/$f" "$QUADLET_DIR/"
    done
}

# ──────────────────────────────────────────────────────────────
# Teardown helpers
# Shared by destroy.sh and reset.sh.
# ──────────────────────────────────────────────────────────────

# Remove everything a stack's installer created: services, containers,
# quadlet files, copied config files, networks, volumes and images.
# Idempotent — safe to run on a stack that is partly or not installed.
# Usage: destroy_stack [--no-confirm] <stack_key>
destroy_stack() {
    local confirm_first=true
    if [ "${1:-}" = "--no-confirm" ]; then
        confirm_first=false
        shift
    fi

    local key="$1"
    local name="${STACK_NAMES[$key]}"
    local qdir="${QUADLET_DIR:-$HOME/.config/containers/systemd}"
    local -a services volumes quadlet_files images config_files
    IFS=',' read -ra services <<< "${STACK_SERVICES[$key]}"
    IFS=',' read -ra volumes <<< "${STACK_VOLUMES[$key]}"
    IFS=',' read -ra quadlet_files <<< "${STACK_QUADLETS[$key]}"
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

    local svc f vol img net
    if is_docker; then
        if [ -d "$COMPOSE_DEPLOY_DIR/$key" ]; then
            echo "  Stopping compose project $key..."
            compose_cmd "$key" down --remove-orphans &>/dev/null || true
        fi
        for svc in "${services[@]}"; do
            engine rm -f "$(svc_container "$svc")" &>/dev/null || true
        done
        rm -rf "${COMPOSE_DEPLOY_DIR:?}/$key"
    else
        for svc in "${services[@]}"; do
            echo "  Stopping $svc..."
            systemctl --user stop "$svc" 2>/dev/null || true
            systemctl --user disable "$svc" 2>/dev/null || true
            # Quadlet ContainerName= always matches the service name; catch any
            # container left behind outside systemd (e.g. a failed start).
            engine rm -f "${svc%.service}" &>/dev/null || true
        done
    fi

    # Every quadlet <name>.network has NetworkName=<name>, and the compose
    # files use the same network names.
    for f in "${quadlet_files[@]}"; do
        if [[ "$f" == *.network ]]; then
            net="${f%.network}"
            is_docker || systemctl --user stop "${net}-network.service" 2>/dev/null || true
            if engine network inspect "$net" &>/dev/null; then
                echo "  Removing network $net..."
                engine network rm "$net" &>/dev/null || true
            fi
        fi
    done

    if ! is_docker; then
        # .volume quadlets generate <name>-volume.service oneshot units.
        for f in "${quadlet_files[@]}"; do
            [[ "$f" == *.volume ]] && systemctl --user stop "${f%.volume}-volume.service" 2>/dev/null || true
        done
        for f in "${quadlet_files[@]}" "${config_files[@]}"; do
            [ -n "$f" ] && rm -f "$qdir/$f"
        done
        systemctl --user daemon-reload
        systemctl --user reset-failed 2>/dev/null || true
    fi

    for vol in "${volumes[@]}"; do
        echo "  Removing volume $vol..."
        engine volume rm "$vol" &>/dev/null || true
    done

    for img in "${images[@]}"; do
        echo "  Removing image $img..."
        engine rmi "$img" &>/dev/null || true
    done

    echo -e "  ${GREEN}$name destroyed.${NC}"
    echo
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
    local required_vars="POSTGRES_USER POSTGRES_PASSWORD POSTGRES_DB PGADMIN_DEFAULT_EMAIL PGADMIN_DEFAULT_PASSWORD MONGO_INITDB_ROOT_USERNAME MONGO_INITDB_ROOT_PASSWORD JUPYTER_TOKEN PROXY_DOMAIN GF_SECURITY_ADMIN_PASSWORD"
    for var in $required_vars; do
        if [ -z "${!var:-}" ]; then
            echo -e "  ${YELLOW}!${NC} $var is not set in .env"
            warnings=$((warnings + 1))
        fi
    done

    # Warn if passwords still use default changeme_ values
    local password_vars="POSTGRES_PASSWORD PGADMIN_DEFAULT_PASSWORD MONGO_INITDB_ROOT_PASSWORD JUPYTER_TOKEN GF_SECURITY_ADMIN_PASSWORD"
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
ui_choose() {
    local header="$1"
    shift
    local options=("$@")

    if [ "$HAS_GUM" = true ]; then
        printf '%s\n' "${options[@]}" | gum filter --header="$header" --header.foreground="111" --limit=1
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
# Usage: ui_spin "Pulling images..." podman pull grafana/grafana:11.6.0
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
# Usage: ui_header "Homelab Containers — Backup"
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

# Print warning message.
ui_warning() { echo -e "  ${YELLOW}!${NC} $1"; }

# Print error message.
ui_error() { echo -e "  ${RED}✗${NC} $1"; }

# Print a section header.
ui_section() { echo -e "  ${BOLD}$1${NC}"; }

# Pause and wait for Enter before continuing.
ui_pause() { echo; echo -e "  ${DIM}Press Enter to continue...${NC}"; read -r; }

# Return a colored tag for menu display: [this server] or [servername]
stack_marker() {
    local stack="$1"
    load_config 2>/dev/null || return

    if [ "${DEPLOYMENT_MODE:-single}" = "single" ]; then
        return  # no markers needed in single-server mode
    fi

    if is_local_stack "$stack"; then
        echo -e " ${GREEN}[this server]${NC}"
    else
        local i
        for (( i=1; i<=SERVER_COUNT; i++ )); do
            local stacks_var="SERVER_${i}_STACKS"
            local name_var="SERVER_${i}_NAME"
            if echo ",${!stacks_var}," | grep -q ",${stack},"; then
                echo -e " ${CYAN}[${!name_var}]${NC}"
                return
            fi
        done
    fi
}
