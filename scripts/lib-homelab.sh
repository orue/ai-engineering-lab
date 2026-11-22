#!/usr/bin/env bash
# lib-homelab.sh — Shared helper functions and stack data for homelab-containers
# Source this file from all scripts in scripts/.

HOMELAB_CONF="${HOMELAB_CONF:-$HOME/.config/containers/systemd/.homelab.conf}"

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

# ──────────────────────────────────────────────────────────────
# Gum detection and Catppuccin Macchiato theme
# ──────────────────────────────────────────────────────────────

HAS_GUM=false
command -v gum &>/dev/null && HAS_GUM=true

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
    IFS=',' read -ra services <<< "${STACK_SERVICES[$key]}"
    for svc in "${services[@]}"; do
        if systemctl --user is-active "$svc" &>/dev/null || systemctl --user is-enabled "$svc" &>/dev/null 2>&1; then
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

# Check podman is installed and user lingering is enabled. Exits 1 (with the
# same messages every install script used to print inline) if either is missing.
check_install_prereqs() {
    if ! command -v podman &>/dev/null; then
        ui_error "podman is not installed. See docs/INSTALL-PODMAN.md"
        exit 1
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
    for svc in "${services[@]}"; do
        echo "  Stopping $svc..."
        systemctl --user stop "$svc" 2>/dev/null || true
        systemctl --user disable "$svc" 2>/dev/null || true
        # Quadlet ContainerName= always matches the service name; catch any
        # container left behind outside systemd (e.g. a failed start).
        podman rm -f "${svc%.service}" &>/dev/null || true
    done

    # Quadlet networks: <name>.network -> <name>-network.service, and every
    # quadlet's NetworkName= matches its filename stem.
    for f in "${quadlet_files[@]}"; do
        if [[ "$f" == *.network ]]; then
            net="${f%.network}"
            systemctl --user stop "${net}-network.service" 2>/dev/null || true
            if podman network exists "$net" 2>/dev/null; then
                echo "  Removing network $net..."
                podman network rm -f "$net" &>/dev/null || true
            fi
        fi
    done

    for f in "${quadlet_files[@]}" "${config_files[@]}"; do
        rm -f "$qdir/$f"
    done

    systemctl --user daemon-reload

    for vol in "${volumes[@]}"; do
        echo "  Removing volume $vol..."
        podman volume rm "$vol" 2>/dev/null || true
    done

    for img in "${images[@]}"; do
        echo "  Removing image $img..."
        podman rmi "$img" 2>/dev/null || true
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
