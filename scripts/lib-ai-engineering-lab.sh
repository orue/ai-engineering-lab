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

# Where Docker compose projects are deployed (one subdir per stack).
COMPOSE_DEPLOY_DIR="${COMPOSE_DEPLOY_DIR:-$HOME/.config/ai-engineering-lab/compose}"

# Image versions upgrade.sh chose on this server, kept outside the repo so
# `git pull` never conflicts with them. One "<repo ref> <chosen ref>" per line.
AI_ENGINEERING_LAB_IMAGE_PINS="${AI_ENGINEERING_LAB_IMAGE_PINS:-$HOME/.config/ai-engineering-lab/image-pins}"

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

STACK_ORDER=("postgresql" "dashboard" "caddy-proxy" "monitoring")

declare -A STACK_NAMES=(
    [postgresql]="PostgreSQL + pgAdmin"
    [dashboard]="Dashboard"
    [caddy-proxy]="Caddy Proxy (TLS)"
    [monitoring]="Monitoring (Prometheus + Grafana)"
)

declare -A STACK_DESCRIPTIONS=(
    [postgresql]="Database + admin UI"
    [dashboard]="Service overview page"
    [caddy-proxy]="TLS reverse proxy"
    [monitoring]="Metrics + dashboards"
)

declare -A STACK_SERVICES=(
    [postgresql]="postgresql.service,pgadmin.service"
    [dashboard]="dashboard.service"
    [caddy-proxy]="caddy-proxy.service"
    [monitoring]="prometheus.service,grafana.service,node-exporter.service,podman-exporter.service"
)

declare -A STACK_QUADLETS=(
    [postgresql]="postgresql.container,pgadmin.container,postgresql.volume,pgadmin.volume,postgresql.network"
    [dashboard]="dashboard.container,dashboard.volume,dashboard-config.volume,dashboard.network"
    [caddy-proxy]="caddy-proxy.container,caddy-proxy-data.volume,caddy-proxy-config.volume,caddy-proxy.network"
    [monitoring]="prometheus.container,node-exporter.container,podman-exporter.container,grafana.container,prometheus-data.volume,grafana-data.volume,monitoring.network"
)

declare -A STACK_VOLUMES=(
    [postgresql]="postgresql-data,pgadmin-data"
    [dashboard]="dashboard-app,dashboard-config"
    [caddy-proxy]="caddy-proxy-data,caddy-proxy-config"
    [monitoring]="prometheus-data,grafana-data"
)

declare -A STACK_IMAGES=(
    [postgresql]="docker.io/library/postgres:17,docker.io/dpage/pgadmin4:9.12"
    [dashboard]="docker.io/library/caddy:2.11.2-alpine"
    [caddy-proxy]="docker.io/library/caddy:2.11.2-alpine"
    [monitoring]="docker.io/prom/prometheus:v3.3.0,docker.io/prom/node-exporter:v1.9.0,quay.io/navidys/prometheus-podman-exporter:v1.14.1,docker.io/grafana/grafana:11.6.0"
)

# Config files an install script copies into ~/.config/containers/systemd/
# (beyond the quadlets themselves). Removed by destroy_stack. Stacks that seed
# their config into a volume instead (dashboard, caddy-proxy) have no entry
# here.
declare -A STACK_CONFIG_FILES=(
    [monitoring]="prometheus.yml,grafana-datasource.yml,grafana-dashboards.yml"
)

# Helper images pulled by install scripts (not by any quadlet) for one-shot
# volume seeding. Removed by reset.sh.
HELPER_IMAGES=("docker.io/library/alpine:latest")

declare -A STACK_SCRIPTS=(
    [postgresql]="install-postgresql.sh"
    [dashboard]="install-dashboard.sh"
    [caddy-proxy]="install-caddy-proxy.sh"
    [monitoring]="install-monitoring.sh"
)

# Service-level data: display name, port, protocol per service
# Format: "DisplayName:port:protocol" (port empty = internal only)
declare -A SERVICE_INFO=(
    [postgresql.service]="PostgreSQL:5432:tcp"
    [pgadmin.service]="pgAdmin:5050:http"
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
    [dashboard.service]="8090/tcp"
    [caddy-proxy.service]="8443/tcp"
    [grafana.service]="3000/tcp"
    [prometheus.service]="9090/tcp"
)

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
# A "service" (e.g. postgresql.service) is a systemd unit under Podman and the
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
    [ -n "$(find "$1" -maxdepth 1 -mindepth 1 \( -type d -o -name '*.tar.gz' \) -print -quit 2>/dev/null)" ]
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

# Podman's monitoring definitions, kept so apply_runtime_settings can
# restore them, and Docker's, which it swaps in: podman-exporter talks to the
# Podman socket, so Docker uses cAdvisor for container metrics instead.
_PODMAN_MONITORING_SERVICES="${STACK_SERVICES[monitoring]}"
_PODMAN_MONITORING_IMAGES="${STACK_IMAGES[monitoring]}"
_DOCKER_MONITORING_SERVICES="prometheus.service,grafana.service,node-exporter.service,cadvisor.service"
_DOCKER_MONITORING_IMAGES="docker.io/prom/prometheus:v3.3.0,docker.io/prom/node-exporter:v1.9.0,gcr.io/cadvisor/cadvisor:v0.52.1,docker.io/grafana/grafana:11.6.0"
# Every default image ref the repo uses on either runtime, noted before pins
# are applied to STACK_IMAGES: only these can be pinned.
declare -A _AI_ENGINEERING_LAB_DEFAULT_IMAGES=()
for _csv in "${STACK_IMAGES[@]}" "$_DOCKER_MONITORING_IMAGES"; do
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
    # the user's home; point the CLI (and cAdvisor in compose/monitoring) at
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

    if is_docker; then
        STACK_SERVICES[monitoring]="$_DOCKER_MONITORING_SERVICES"
        STACK_IMAGES[monitoring]="$_DOCKER_MONITORING_IMAGES"
    else
        STACK_SERVICES[monitoring]="$_PODMAN_MONITORING_SERVICES"
        STACK_IMAGES[monitoring]="$_PODMAN_MONITORING_IMAGES"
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
# PostgreSQL's version
# ──────────────────────────────────────────────────────────────
# A data directory only works with the major version that created it, and from
# 18 the official image won't start with the volume where this stack mounts it.
# So upgrade.sh leaves PostgreSQL on the repo's ref (minor releases arrive
# through update.sh).

# Is this an image upgrade.sh must not move to another version?
image_held() { [ "${1%:*}" = "docker.io/library/postgres" ]; }

# upgrade.sh used to pin PostgreSQL to :latest. Drop such a pin and put the
# deployed definitions back on the repo's ref. Sets POSTGRES_PIN_DROPPED.
drop_postgres_latest_pin() {
    local latest="docker.io/library/postgres:latest" ref def=""
    local -a refs files
    POSTGRES_PIN_DROPPED=false
    IFS=',' read -ra refs <<< "${STACK_IMAGES[postgresql]}"
    for ref in "${refs[@]}"; do
        # STACK_IMAGES holds the pinned ref when there is a pin.
        if [ "$ref" = "$latest" ]; then def=$(pin_default_of "$ref"); fi
    done
    [ -n "$def" ] && [ "$def" != "$latest" ] || return 0

    set_image_pin "$def" "$def"
    swap_stack_image "$latest" "$def"
    mapfile -t files < <(deployed_stack_files)
    replace_image_ref "$latest" "$def" "${files[@]}"
    is_docker || systemctl --user daemon-reload
    POSTGRES_PIN_DROPPED=true
    ui_warning "Removed the saved pin that moved ${def} to ${latest}: that version can't start on this stack's data volume."
    echo "    PostgreSQL is back on ${def}."
}

# drop_postgres_latest_pin, then restart an installed PostgreSQL stack on the
# restored version. For upgrade.sh and update.sh.
repair_postgres_pin() {
    drop_postgres_latest_pin
    [ "$POSTGRES_PIN_DROPPED" = true ] && is_stack_installed postgresql || return 0
    echo "  Restarting PostgreSQL..."
    local svc ok=true
    local -a svcs
    if is_docker; then
        start_stack postgresql || ok=false   # recreates the changed container
    else
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[postgresql]}"
        for svc in "${svcs[@]}"; do service_ctl restart "$svc" || ok=false; done
    fi
    if [ "$ok" = false ]; then
        ui_warning "PostgreSQL didn't restart; check its logs."
    fi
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

# Which runtimes a stack works on (default: both). A stack that only works
# on one blocks switching away from it while it's installed.
declare -A STACK_RUNTIMES=()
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

# Directory a stack's config files (prometheus.yml, ...) go in.
stack_config_dir() {
    if is_docker; then
        echo "$COMPOSE_DEPLOY_DIR/$1"
    else
        echo "$AI_ENGINEERING_LAB_SETTINGS_DIR"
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

# docker compose for a deployed stack: compose_cmd <stack> up -d ...
compose_cmd() {
    local stack="$1"; shift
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
    drop_postgres_latest_pin
    if is_docker; then
        local dir="$COMPOSE_DEPLOY_DIR/$stack"
        mkdir -p "$dir"
        cp "$PROJECT_DIR/compose/$stack/"*.yaml "$dir/"
        apply_image_pins "$dir/"*.yaml
        # Compose reads .env in the project dir for ${VAR} interpolation, and
        # the compose files use it as env_file too.
        ln -sfn "$AI_ENGINEERING_LAB_ENV_FILE" "$dir/.env"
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
# one, is copied as "<name>.<ext>" instead (monitoring's Prometheus scrapes
# cAdvisor there). Needs PROJECT_DIR set by the caller.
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
}

# Fill the dashboard's volumes, which must already exist: its Caddyfile, with
# pgAdmin's host filled in, into dashboard-config; the web app, config.json
# (built from .ai-engineering-lab.conf) and the README and docs into dashboard-app.
# Shared by install-dashboard.sh and update.sh. Runs in a subshell so its
# temp dir is always removed. Needs PROJECT_DIR set by the caller.
seed_dashboard_volumes() (
    local tmp has_config=false pgadmin_host proxy_host i
    tmp=$(mktemp -d) || { ui_error "Could not create a temp dir"; exit 1; }
    trap 'rm -rf "$tmp"' EXIT

    load_config 2>/dev/null && has_config=true
    pgadmin_host=$(get_stack_host "postgresql")

    # The Caddyfile is read inside the container, where localhost is the
    # container itself; host.containers.internal reaches the host.
    proxy_host="$pgadmin_host"
    if [ "$proxy_host" = "localhost" ] || [ "$proxy_host" = "127.0.0.1" ]; then
        proxy_host="host.containers.internal"
    fi
    sed "s|__PGADMIN_HOST__|${proxy_host}|g" "$PROJECT_DIR/configs/dashboard/Caddyfile" > "$tmp/Caddyfile"

    if [ "$has_config" = true ]; then
        {
            printf '{\n'
            printf '  "deployment_mode": "%s",\n' "${DEPLOYMENT_MODE:-single}"
            printf '  "this_server": "%s",\n' "${THIS_SERVER:-localhost}"
            printf '  "hosts": {\n'
            printf '    "postgresql": "%s",\n' "$pgadmin_host"
            printf '    "pgadmin": "%s"\n'     "$pgadmin_host"
            printf '  },\n'
            printf '  "servers": [\n'
            for (( i=1; i<=SERVER_COUNT; i++ )); do
                local name_var="SERVER_${i}_NAME" ip_var="SERVER_${i}_IP" stacks_var="SERVER_${i}_STACKS"
                if [ "$i" -gt 1 ]; then printf ',\n'; fi
                printf '    {"name": "%s", "ip": "%s", "stacks": "%s"}' \
                    "${!name_var}" "${!ip_var}" "${!stacks_var}"
            done
            printf '\n  ]\n'
            printf '}\n'
        } > "$tmp/config.json"
    else
        cat > "$tmp/config.json" << 'ENDJSON'
{
  "deployment_mode": "single",
  "this_server": "localhost",
  "hosts": {},
  "servers": []
}
ENDJSON
    fi

    engine run --rm \
        -v dashboard-config:/data:Z \
        -v "$tmp/Caddyfile:/src/Caddyfile:ro" \
        "$HELPER_IMAGE" \
        cp /src/Caddyfile /data/Caddyfile

    # The project README is copied after docs/*.md, so it replaces the docs
    # index (docs/README.md) on the dashboard's README tab.
    engine run --rm \
        -v dashboard-app:/data:Z \
        -v "$PROJECT_DIR/configs/dashboard:/src:ro" \
        -v "$tmp/config.json:/src-config/config.json:ro" \
        -v "$PROJECT_DIR/docs:/src-docs:ro" \
        -v "$PROJECT_DIR/README.md:/src-readme/README.md:ro" \
        "$HELPER_IMAGE" \
        sh -c '
            cp /src/index.html /src/style.css /src/app.js /data/
            cp /src/marked.min.js /src/purify.min.js /data/
            cp /src-config/config.json /data/
            mkdir -p /data/docs
            cp /src-docs/*.md /data/docs/ 2>/dev/null || true
            cp /src-readme/README.md /data/docs/
        '
)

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

# Load the AI-LAB config file into the current shell
load_config() {
    if [ -f "$AI_ENGINEERING_LAB_CONF" ]; then
        # shellcheck disable=SC1090
        source "$AI_ENGINEERING_LAB_CONF"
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
        && ! loginctl show-user "$USER" 2>/dev/null | grep -q "Linger=yes"; then
        ui_error "User lingering is not enabled."
        echo "    Run: sudo loginctl enable-linger $USER"
        exit 1
    fi
    runtime_preflight "${1:-}"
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
# API socket, which podman-exporter uses.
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
    if dpkg-query -W -f='${Status}' podman-docker 2>/dev/null | grep -q 'ok installed'; then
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
# Usage: copy_stack_quadlets "postgresql"
copy_stack_quadlets() {
    local stack="$1"
    local files
    IFS=',' read -ra files <<< "${STACK_QUADLETS[$stack]}"
    for f in "${files[@]}"; do
        cp "$PROJECT_DIR/quadlets/$stack/$f" "$QUADLET_DIR/"
        apply_image_pins "$QUADLET_DIR/$f"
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

    # Every quadlet <name>.network has NetworkName=<name>, and the compose
    # files use the same network names.
    for f in "${quadlet_files[@]}"; do
        if [[ "$f" == *.network ]]; then
            net="${f%.network}"
            is_docker || systemctl --user stop "${net}-network.service" 2>/dev/null || true
            if engine network inspect "$net" &>/dev/null; then
                echo "  Removing network $net..."
                engine network rm "$net" &>/dev/null || _confirm_removed network "$net" || left=true
            else
                # Not there, unless the runtime isn't answering.
                _confirm_removed network "$net" || left=true
            fi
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
# (The GPU install copied ollama-gpu.container to ollama.container.)
_OLLAMA_LINES="Description=Ollama LLM Server (CPU)|Description=Ollama LLM Server (NVIDIA GPU)"
declare -A _AI_ENGINEERING_LAB_RETIRED_QUADLETS=(
    [jupyterhub.container]="Description=JupyterLab Notebook Server|Description=JupyterHub Multi-User Notebook Server"
    [jupyterhub.network]="NetworkName=jupyterhub"
    [jupyterhub.volume]="VolumeName=jupyterhub-data"
    [mongodb.container]="Description=MongoDB 8.0 Document Database"
    [mongodb.network]="NetworkName=mongodb"
    [mongodb.volume]="VolumeName=mongodb-data"
    [ollama.container]="$_OLLAMA_LINES"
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

# Deployed definitions of stacks no longer in STACK_ORDER, one path per line:
# the lab's quadlet unit files (Podman) or compose project folders (Docker).
# Filesystem only, so it's cheap enough for the menu header.
leftover_definitions() {
    if is_docker; then
        local d name
        for d in "$COMPOSE_DEPLOY_DIR"/*/; do
            [ -d "$d" ] || continue
            name=$(basename "$d")
            [ -n "${STACK_NAMES[$name]:-}" ] || echo "${d%/}"
        done
    else
        local qdir="${QUADLET_DIR:-$AI_ENGINEERING_LAB_SETTINGS_DIR}"
        local -A known=()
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
    LEFTOVER_NETWORKS=() LEFTOVER_VOLUMES=() LEFTOVER_FILES=()
    mapfile -t LEFTOVER_DEFS < <(leftover_definitions)
    [ ${#LEFTOVER_DEFS[@]} -gt 0 ] || return 0

    local qdir="${QUADLET_DIR:-$AI_ENGINEERING_LAB_SETTINGS_DIR}"
    local -a cands_c=() cands_n=() cands_v=()
    local def stem x
    # What the current stacks use is never a leftover, installed or not, even
    # if an old definition names or mounts it.
    local -A keep_u=() keep_c=() keep_n=() keep_v=()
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
                *.network) keep_u["${f%.network}-network.service"]=1; keep_n["${f%.network}"]=1 ;;
            esac
        done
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
    local required_vars="POSTGRES_USER POSTGRES_PASSWORD POSTGRES_DB PGADMIN_DEFAULT_EMAIL PGADMIN_DEFAULT_PASSWORD PROXY_DOMAIN GF_SECURITY_ADMIN_PASSWORD"
    for var in $required_vars; do
        if [ -z "${!var:-}" ]; then
            echo -e "  ${YELLOW}!${NC} $var is not set in .env"
            warnings=$((warnings + 1))
        fi
    done

    # Warn if passwords still use default changeme_ values
    local password_vars="POSTGRES_PASSWORD PGADMIN_DEFAULT_PASSWORD GF_SECURITY_ADMIN_PASSWORD"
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

ui_choose() {
    local header="$1"
    shift
    local options=("$@")

    if [ "$HAS_GUM" = true ]; then
        local h=$(( ${#options[@]} + 1 )) max
        max=$(ui_max_height)
        [ "$h" -gt "$max" ] && h=$max
        printf '%s\n' "${options[@]}" | gum filter --header="$header" --header.foreground="111" --limit=1 --height="$h"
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

# Print warning message.
ui_warning() { echo -e "  ${YELLOW}!${NC} $1"; }

# Print error message.
ui_error() { echo -e "  ${RED}✗${NC} $1"; }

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
