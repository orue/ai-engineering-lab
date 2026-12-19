#!/usr/bin/env bash
# shellcheck disable=SC2329  # step functions run through eval in the plan loop
# uninstall-runtime.sh — Completely remove Podman or Docker from this server:
# containers and data, packages, leftover files, network interfaces and
# firewall chains, and the system changes this project made for it. Ends by
# verifying that no trace is left.
#
# Usage: ./scripts/uninstall-runtime.sh [--runtime podman|docker] [options]
#   --runtime        Which runtime to remove. Defaults to the active one
#                    (RUNTIME= in .ai-engineering-lab.conf) when only it is installed;
#                    with both installed, or none recorded, it asks.
#   --dry-run        Show everything that would be removed, change nothing
#   --verify         Only run the verification checks
#   --yes            No questions or typed confirmation; items the project
#                    can't prove it created (lingering, docker group, ...) are kept
#
# Deletes EVERY container, image, volume and network of the runtime, including
# ones created outside this project. Removing the active runtime is blocked
# while project stacks are installed on it; removing the inactive one also
# deletes the stacks a switch left stopped there (the summary lists them).
# Blocked while a runtime switch is unfinished.
# .env and .ai-engineering-lab.conf are kept (deleting them is Uninstall / Reset's job).
# When the active runtime is removed, RUNTIME= is cleared only when the final
# verification passes; until then the record stays and re-running finishes
# the job. If the other runtime is installed, the menu then offers to make it
# active (./scripts/switch-runtime.sh --activate). Every action is logged to
# ~/.local/state/ai-engineering-lab/logs/. Safe to re-run: on a clean server it changes
# nothing and the verification still passes.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

rt=""
mode="run"            # run | dry-run | verify
assume_yes=false
while [ $# -gt 0 ]; do
    case "$1" in
        --runtime) rt="${2:-}"; shift ;;
        --runtime=*) rt="${1#*=}" ;;
        --dry-run|-n) mode="dry-run" ;;
        --verify) mode="verify" ;;
        --yes|-y) assume_yes=true ;;
        --keep-settings) ;;   # settings are always kept now; accepted for old habits
        -h|--help) sed -n '3,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) ui_error "Unknown option: $1"; exit 1 ;;
    esac
    shift
done
case "$rt" in
    podman|docker|"") ;;
    *) ui_error "--runtime must be podman or docker"; exit 1 ;;
esac
if [ -z "$rt" ]; then
    if runtime_chosen && ! runtime_installed "$(other_runtime)"; then
        rt="$AI_ENGINEERING_LAB_RUNTIME"
    else
        choice=$(ui_choose "Uninstall which runtime?" "Podman" "Docker") || { echo "  Cancelled."; exit 0; }
        rt="${choice,,}"
    fi
fi
if switch_pending && [ "$mode" = "run" ]; then
    ui_error "A runtime switch didn't finish. Roll it back first: ./scripts/switch-runtime.sh --rollback"
    exit 1
fi
# Is the runtime being removed the active one? (Otherwise it's the inactive one.)
# With no runtime recorded, it's treated as the active one.
REMOVING_ACTIVE=false
{ [ "$rt" = "$AI_ENGINEERING_LAB_RUNTIME" ] || ! runtime_chosen; } && REMOVING_ACTIVE=true
ACTIVE_RT="$AI_ENGINEERING_LAB_RUNTIME"

RT_NAME="${rt^}"
OTHER="docker"; [ "$rt" = "docker" ] && OTHER="podman"
OTHER_NAME="${OTHER^}"
ME="${USER:-$(id -un)}"
UID_NUM="$(id -u)"
RUN_USER_DIR="/run/user/${UID_NUM}"

# Act as the runtime being removed (in this process only; the record isn't
# changed until the end).
act_as_runtime "$rt"
if [ "$rt" = "docker" ]; then DOCKER_MODE=$(detect_docker_mode); apply_runtime_settings; fi

# ──────────────────────────────────────────────────────────────
# Logging and the action plan
# ──────────────────────────────────────────────────────────────

LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/ai-engineering-lab/logs"
LOG=""
log() { [ -n "$LOG" ] && echo "[$(date '+%F %T')] $*" >> "$LOG"; return 0; }

# Every change is planned first (so the dry run and the confirmation show
# exactly what will happen), then executed in order.
ACT_STEP=() ACT_DESC=() ACT_CMD=()
plan() {  # plan <step> <description> <command> [args...]
    local step="$1" desc="$2"; shift 2
    ACT_STEP+=("$step")
    ACT_DESC+=("$desc")
    ACT_CMD+=("$(printf '%q ' "$@")")
}

NOTES=()   # things kept or not done, with the reason
note() { NOTES+=("$1"); }

STEP_NAMES=(
    ""
    "Stop and remove all ${RT_NAME} containers, pods, data and units"
    "Purge packages"
    "Remove leftover files"
    "Undo system changes"
)

# ──────────────────────────────────────────────────────────────
# Facts about the host
# ──────────────────────────────────────────────────────────────

# The checks below capture the output before matching: grep -q exits at the first
# match and the command writing to it would get SIGPIPE, failing the pipeline.
pkg_installed() {
    local status
    status=$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null) || status=""
    [[ $status == *"install ok installed"* ]]
}
# Removed but not purged: only its config files are left ("rc").
pkg_config_left() {
    local abbrev
    abbrev=$(dpkg-query -W -f='${db:Status-Abbrev}' "$1" 2>/dev/null) || abbrev=""
    grep -q '^rc' <<< "$abbrev"
}
# Is a containerd package among those kept?
containerd_kept() {
    local kept
    printf -v kept '%s\n' "${KEPT_PKGS[@]}"
    grep -qxE 'containerd(\.io)?' <<< "$kept"
}
# Is the user (default: the current one) in the docker group?
in_docker_group() {
    local groups
    groups=$(id -nG "$@") || groups=""
    grep -qw docker <<< "$groups"
}
# Questions are asked only in an interactive real run.
can_ask() { [ "$assume_yes" != true ] && [ "$mode" = "run" ]; }
user_unit_known() { systemctl --user cat "$1" &>/dev/null; }
system_unit_known() { systemctl cat "$1" &>/dev/null; }
other_installed() { runtime_installed "$OTHER"; }
# Does the other runtime still need lingering? (Podman always; Docker rootless.)
other_needs_linger() {
    other_installed || return 1
    [ "$OTHER" = "podman" ] && return 0
    [ -f "$HOME/.config/systemd/user/docker.service" ]
}

# Project stacks still installed under this runtime (asked of the runtime).
dependent_stacks() {
    command -v "$rt" &>/dev/null || return 0
    local stack svc c
    local -a svcs
    local names=""
    if [ "$rt" = "docker" ]; then
        names=$(engine ps -a --format '{{.Names}}' 2>/dev/null || true)
    else
        names=$(podman ps -a --format '{{.Names}}' 2>/dev/null || true)
    fi
    for stack in "${STACK_ORDER[@]}"; do
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do
            c="${svc%.service}"
            if grep -qxF "$c" <<< "$names" \
               || { [ "$rt" = "podman" ] && [ -f "$QUADLET_DIR/$c.container" ]; } \
               || { [ "$rt" = "docker" ] && [ -d "$COMPOSE_DEPLOY_DIR/$stack" ]; }; then
                echo "$stack"
                break
            fi
        done
    done
}

# Stacks a switch left stopped on this (inactive) runtime: containers,
# parked quadlets or any of their volumes.
kept_stacks() {
    command -v "$rt" &>/dev/null || return 0
    local stack vol vols_here
    local -a vols
    local deps
    deps=$(dependent_stacks)
    vols_here=$(engine volume ls -q 2>/dev/null || true)
    for stack in "${STACK_ORDER[@]}"; do
        if grep -qxF "$stack" <<< "$deps" || { [ "$rt" = podman ] && stack_parked "$stack"; }; then
            echo "$stack"; continue
        fi
        IFS=',' read -ra vols <<< "${STACK_VOLUMES[$stack]}"
        for vol in "${vols[@]}"; do
            if grep -qxF "$vol" <<< "$vols_here"; then echo "$stack"; break; fi
        done
    done
}

# Counts of everything in the runtime, so the summary can say what goes.
runtime_inventory() {
    command -v "$rt" &>/dev/null || return 0
    local c i v
    if [ "$rt" = "docker" ]; then
        engine info &>/dev/null || { echo "daemon not reachable — its data is deleted with the files below"; return 0; }
        c=$(engine ps -aq 2>/dev/null | wc -l); i=$(engine images -q 2>/dev/null | sort -u | wc -l); v=$(engine volume ls -q 2>/dev/null | wc -l)
    else
        c=$(podman ps -aq 2>/dev/null | wc -l); i=$(podman images -q 2>/dev/null | sort -u | wc -l); v=$(podman volume ls -q 2>/dev/null | wc -l)
    fi
    echo "${c// /} containers, ${i// /} images, ${v// /} volumes (all deleted)"
}

# ──────────────────────────────────────────────────────────────
# Step definitions (planning only — nothing runs here)
# ──────────────────────────────────────────────────────────────

RT_UNITS_PODMAN=(podman.socket podman.service podman-auto-update.timer podman-auto-update.service
    podman-restart.service podman-clean-transient.service podman-kube@.service)
RT_UNITS_DOCKER=(docker.socket docker.service containerd.service)

plan_stop() {
    local u inv
    inv=$(runtime_inventory)
    if [ "$rt" = "podman" ]; then
        if command -v podman &>/dev/null; then
            plan 1 "Remove all pods and containers" podman_rm_all
            plan 1 "podman system reset --force — ${inv}" podman system reset --force
        fi
        for u in "${RT_UNITS_PODMAN[@]}"; do
            [[ "$u" == *@* ]] && continue
            user_unit_known "$u" && plan 1 "Stop and disable user unit $u" systemctl --user disable --now "$u"
            system_unit_known "$u" && plan 1 "Stop and disable system unit $u" sudo systemctl disable --now "$u"
        done
        # Other podman units systemd has loaded (newer Podman versions ship
        # more, e.g. podman-user-wait-network-online.service).
        local -A listed=()
        for u in "${RT_UNITS_PODMAN[@]}"; do listed["$u"]=1; done
        while IFS= read -r u; do
            [ -n "$u" ] && [ -z "${listed[$u]:-}" ] && plan 1 "Stop user unit $u" stop_unit --user "$u"
        done < <(systemctl --user list-units --all --no-legend --plain 2>/dev/null | awk '{print $1}' | grep podman || true)
        while IFS= read -r u; do
            [ -n "$u" ] && [ -z "${listed[$u]:-}" ] && plan 1 "Stop system unit $u" stop_unit --system "$u"
        done < <(systemctl list-units --all --no-legend --plain 2>/dev/null | awk '{print $1}' | grep podman || true)
    else
        if command -v docker &>/dev/null; then
            plan 1 "Remove all containers, then docker system prune -a --volumes — ${inv}" docker_prune_all
        fi
        if [ -f "$HOME/.config/systemd/user/docker.service" ]; then
            plan 1 "Stop and disable the rootless Docker daemon (user docker.service)" systemctl --user disable --now docker.service
            command -v dockerd-rootless-setuptool.sh &>/dev/null && \
                plan 1 "dockerd-rootless-setuptool.sh uninstall" dockerd-rootless-setuptool.sh uninstall -f
        fi
        for u in "${RT_UNITS_DOCKER[@]}"; do
            system_unit_known "$u" && plan 1 "Stop and disable system unit $u" sudo systemctl disable --now "$u"
        done
    fi
    return 0
}

# Stop and disable a unit that may have no [Install] section or no unit file
# left (systemctl disable fails on those); the files go in step 3.
stop_unit() {  # stop_unit --user|--system <unit>
    if [ "$1" = "--user" ]; then
        systemctl --user stop "$2" || true
        systemctl --user disable "$2" 2>/dev/null || true
    else
        sudo systemctl stop "$2" || true
        sudo systemctl disable "$2" 2>/dev/null || true
    fi
}

podman_rm_all() {
    podman pod rm -af || true
    podman rm -af || true
}
docker_prune_all() {
    engine info &>/dev/null || { echo "Docker daemon not reachable; skipping prune"; return 0; }
    local ids
    ids=$(engine ps -aq)
    # shellcheck disable=SC2086
    [ -n "$ids" ] && engine rm -f $ids
    engine system prune -a -f --volumes
}

# Never autoremoved, even if a runtime's Recommends pulled them in.
PROTECTED_PKGS='^(apparmor|openssh-.*|git|git-man|sudo|curl|wget|ca-certificates|gnupg.*|gpg.*|perl|perl-base|less|xz-utils|iptables|nftables|ufw|systemd.*|libsystemd.*|libpam-.*|libnss-.*|python3.*|iproute2|dbus.*|tzdata|networkd-dispatcher)$'
PRE_ORPHANS=""
apt_orphans() { apt-get -s autoremove --purge 2>/dev/null | awk '/^Purg /{print $2}' | sort -u | tr '\n' ' '; }
autoremove_new_orphans() {
    local r new=()
    local -A pre=()
    for r in $PRE_ORPHANS; do pre["$r"]=1; done
    for r in $(apt_orphans); do
        [ -n "${pre[$r]:-}" ] || [[ "$r" =~ $PROTECTED_PKGS ]] || new+=("$r")
    done
    [ ${#new[@]} -eq 0 ] && { echo "No orphaned packages"; return 0; }
    sudo apt-get purge -y "${new[@]}"
}

PURGE_PKGS=() KEPT_PKGS=()
plan_packages() {
    local -a cands=() list
    local p
    if [ "$rt" = "podman" ]; then list=("${PODMAN_PURGE_PACKAGES[@]}"); else list=("${DOCKER_PURGE_PACKAGES[@]}"); fi
    # Also ones removed earlier without a purge: only config files are left.
    for p in "${list[@]}"; do { pkg_installed "$p" || pkg_config_left "$p"; } && cands+=("$p"); done
    PURGE_PKGS=() KEPT_PKGS=()
    [ ${#cands[@]} -gt 0 ] || return 0

    # Keep a package if purging it would also remove something outside this
    # runtime's list — e.g. the other runtime, which shares runc/crun/uidmap.
    local -A is_cand=()
    for p in "${cands[@]}"; do is_cand["$p"]=1; done
    local removed extra
    for p in "${cands[@]}"; do
        removed=$(apt-get -s purge "$p" 2>/dev/null | awk '/^Purg /{print $2}')
        extra=""
        local r
        for r in $removed; do
            [ -n "${is_cand[$r]:-}" ] || extra+="$r "
        done
        if [ -n "$extra" ]; then
            KEPT_PKGS+=("$p")
            note "Kept package $p — ${extra% } still needs it"
        else
            PURGE_PKGS+=("$p")
        fi
    done

    if [ ${#PURGE_PKGS[@]} -gt 0 ]; then
        local held
        held=$(apt-mark showhold "${PURGE_PKGS[@]}" 2>/dev/null | tr '\n' ' ')
        [ -n "$held" ] && plan 2 "Release apt holds: ${held% }" sudo apt-mark unhold "${PURGE_PKGS[@]}"
        plan 2 "apt-get purge: ${PURGE_PKGS[*]}" sudo apt-get purge -y "${PURGE_PKGS[@]}"
        # autoremove, but only for what this purge orphans: packages that were
        # already orphaned before are left alone, and core system packages
        # (which a runtime's Recommends may have pulled in) are kept by
        # marking them manually installed.
        PRE_ORPHANS=$(apt_orphans)
        local r
        local -a orphans=() protect=()
        local -A purging=() pre=()
        for r in "${PURGE_PKGS[@]}"; do purging["$r"]=1; done
        for r in $PRE_ORPHANS; do pre["$r"]=1; done
        for r in $(apt-get -s purge --autoremove "${PURGE_PKGS[@]}" 2>/dev/null | awk '/^Purg /{print $2}'); do
            { [ -n "${purging[$r]:-}" ] || [ -n "${pre[$r]:-}" ]; } && continue
            if [[ "$r" =~ $PROTECTED_PKGS ]]; then protect+=("$r"); else orphans+=("$r"); fi
        done
        if [ ${#protect[@]} -gt 0 ]; then
            plan 2 "Keep system packages ${RT_NAME} pulled in (apt-mark manual): ${protect[*]}" \
                sudo apt-mark manual "${protect[@]}"
        fi
        plan 2 "apt-get autoremove --purge, limited to packages ${RT_NAME} pulled in (recalculated when it runs; at most: ${orphans[*]:-none})" autoremove_new_orphans
    fi
    return 0
}

# .env and .ai-engineering-lab.conf live in ~/.config/containers/systemd, which a
# Podman removal deletes. They are kept: copied aside before anything
# changes and put back right after the delete.
SETTINGS_NAMES=(.env .ai-engineering-lab.conf)
SETTINGS_FILES=()
settings_present() {
    local f
    SETTINGS_FILES=()
    for f in "${SETTINGS_NAMES[@]}"; do
        [ -f "$AI_ENGINEERING_LAB_SETTINGS_DIR/$f" ] && SETTINGS_FILES+=("$AI_ENGINEERING_LAB_SETTINGS_DIR/$f")
    done
    return 0
}

# What's in ~/.config/containers besides the kept settings files.
config_containers_left() {
    [ -d "$HOME/.config/containers" ] || return 0
    local keep=() f
    for f in "${SETTINGS_NAMES[@]}"; do keep+=(! -path "$AI_ENGINEERING_LAB_SETTINGS_DIR/$f"); done
    find "$HOME/.config/containers" -mindepth 1 ! -path "$AI_ENGINEERING_LAB_SETTINGS_DIR" "${keep[@]}" 2>/dev/null | head -5
}

plan_files() {
    local -a dirs=() d
    if [ "$rt" = "podman" ]; then
        dirs=(/var/lib/containers /etc/containers /run/containers
              "$HOME/.local/share/containers" "$HOME/.cache/containers"
              "$RUN_USER_DIR/containers" "$RUN_USER_DIR/libpod"
              "$AI_ENGINEERING_LAB_PARKED_DIR/podman")
        settings_present
        if [ -n "$(config_containers_left)" ]; then
            plan 3 "Delete $HOME/.config/containers" sudo rm -rf "$HOME/.config/containers"
            if [ ${#SETTINGS_FILES[@]} -gt 0 ]; then
                plan 3 "Put .env/.ai-engineering-lab.conf back into $AI_ENGINEERING_LAB_SETTINGS_DIR" restore_settings_stash
                note "Kept .env and .ai-engineering-lab.conf — copied to $AI_ENGINEERING_LAB_SETTINGS_STASH while ~/.config/containers is deleted, then put back"
            fi
        fi
    else
        dirs=(/var/lib/docker /etc/docker /run/docker /run/docker.sock /var/run/docker.sock
              "$HOME/.docker" "$HOME/.local/share/docker"
              "$HOME/.config/systemd/user/docker.service"
              "$HOME/.config/systemd/user/default.target.wants/docker.service"
              "$DOCKER_APT_SOURCE" "$DOCKER_APT_KEY" /etc/apt/sources.list.d/docker.list
              "$COMPOSE_DEPLOY_DIR")
        # containerd's data goes too, unless a containerd package is kept
        # because something else still needs it.
        if ! containerd_kept; then
            dirs+=(/var/lib/containerd /run/containerd)
        fi
    fi
    for d in "${dirs[@]}"; do
        if [ -e "$d" ] || [ -L "$d" ]; then
            plan 3 "Delete $d" sudo rm -rf "$d"
        fi
    done
    plan_foreign_install
    plan 3 "Reload systemd (system and user)" reload_systemd
    return 0
}

# A runtime binary on PATH that no package owns — built from source or
# unpacked from a release (e.g. /usr/local/bin/podman) — plus its files under
# the same prefix: bin, libexec, systemd units and generators, tmpfiles, man
# pages and completions named <runtime>*. Files a package owns are skipped.
foreign_install_files() {
    local b prefix f
    local -a found=()
    local -A seen=()
    while IFS= read -r b; do
        [ -n "$b" ] || continue
        b=$(readlink -f "$b")
        prefix=$(dirname "$(dirname "$b")")
        [ -n "${seen[$b]:-}" ] || { seen["$b"]=1; found+=("$b"); }
        while IFS= read -r f; do
            [ -n "$f" ] && [ -z "${seen[$f]:-}" ] && { seen["$f"]=1; found+=("$f"); }
        done < <(find "$prefix"/{bin,sbin,libexec,lib/systemd,lib/tmpfiles.d,share/man,share/bash-completion,share/zsh,share/fish} \
                    -maxdepth 3 -name "${rt}*" 2>/dev/null || true)
    done < <(type -aP "$rt" "${rt}d" 2>/dev/null || true)
    [ ${#found[@]} -gt 0 ] || return 0
    # One dpkg call for all of them; keep only the ones no package owns.
    local -A owned=()
    while IFS= read -r f; do
        [ -n "$f" ] && owned["$f"]=1
    done < <(dpkg -S "${found[@]}" 2>/dev/null | grep -v '^diversion' | sed 's/^.*: //')
    for f in "${found[@]}"; do
        [ -n "${owned[$f]:-}" ] || echo "$f"
    done
}

plan_foreign_install() {
    local -a files=()
    mapfile -t files < <(foreign_install_files)
    [ ${#files[@]} -gt 0 ] || return 0
    local bin ver more=""
    bin=$(type -P "$rt" 2>/dev/null || type -P "${rt}d" 2>/dev/null || echo "${files[0]}")
    ver=$(runtime_version "$rt")
    [ ${#files[@]} -gt 1 ] && more=" and $(( ${#files[@]} - 1 )) more file(s) next to it"
    local what="${RT_NAME}${ver:+ $ver} at ${bin}${more} — not installed with apt (built from source or a release download)"
    log "Found ${RT_NAME} outside apt: ${files[*]}"
    if can_ask && ui_confirm "Found ${what}. Delete it?" "No"; then
        plan 3 "Delete ${what} (you chose to)" sudo rm -rf "${files[@]}"
    else
        note "Kept ${what}$([ "$mode" = "dry-run" ] && echo " (you'll be asked)"). Remove it the way it was installed, or re-run and answer yes"
    fi
    return 0
}

# Copy the settings aside before anything changes. A durable folder, not
# /tmp: if the run dies, the EXIT trap (or the next library load) puts them back.
stash_settings() {
    [ ${#SETTINGS_FILES[@]} -gt 0 ] || return 0
    rm -rf "$AI_ENGINEERING_LAB_SETTINGS_STASH"
    mkdir -p "$AI_ENGINEERING_LAB_SETTINGS_STASH"
    chmod 700 "$AI_ENGINEERING_LAB_SETTINGS_STASH"
    cp -p "${SETTINGS_FILES[@]}" "$AI_ENGINEERING_LAB_SETTINGS_STASH/"
    trap restore_settings_stash EXIT
    log "Settings copied to $AI_ENGINEERING_LAB_SETTINGS_STASH"
}
reload_systemd() {
    sudo systemctl daemon-reload || true
    sudo systemctl reset-failed 2>/dev/null || true
    systemctl --user daemon-reload 2>/dev/null || true
    systemctl --user reset-failed 2>/dev/null || true
}

# Interfaces, firewall chains and nftables tables each runtime creates.
iface_pattern() { [ "$rt" = "docker" ] && echo '^(docker0|br-[0-9a-f]{12})$' || echo '^(podman[0-9]+|cni-podman[0-9]+)$'; }
chain_pattern() { [ "$rt" = "docker" ] && echo '^DOCKER' || echo '^(NETAVARK|CNI-|PODMAN)'; }
nft_pattern()   { [ "$rt" = "docker" ] && echo 'docker' || echo '(netavark|podman)'; }

runtime_ifaces() {
    ip -o link show 2>/dev/null | awk -F': ' '{print $2}' | sed 's/@.*//' | grep -E "$(iface_pattern)" || true
}
# "cmd table chain" for each runtime chain (needs root to read).
runtime_chains() {
    local cmd t
    for cmd in iptables ip6tables; do
        command -v "$cmd" &>/dev/null || continue
        for t in filter nat mangle raw; do
            sudo -n "$cmd" -t "$t" -S 2>/dev/null | awk '/^-N /{print $2}' | grep -E "$(chain_pattern)" \
                | sed "s/^/$cmd $t /" || true
        done
    done
}
runtime_nft_tables() {
    command -v nft &>/dev/null || return 0
    sudo -n nft list tables 2>/dev/null | awk '{print $2" "$3}' | grep -E "$(nft_pattern)" || true
}

# Remove the runtime's chains: drop rules that jump into them, then flush
# and delete them. UFW's own chains are never touched.
remove_firewall_chains() {
    local cmd t c rule pat
    pat=$(chain_pattern)
    for cmd in iptables ip6tables; do
        command -v "$cmd" &>/dev/null || continue
        for t in filter nat mangle raw; do
            local -a chains=()
            mapfile -t chains < <(sudo "$cmd" -t "$t" -S 2>/dev/null | awk '/^-N /{print $2}' | grep -E "$pat" || true)
            [ ${#chains[@]} -gt 0 ] || continue
            # Rules in other chains that jump to a runtime chain.
            while IFS= read -r rule; do
                [ -n "$rule" ] || continue
                echo "${rule/#-A /-D }" | xargs sudo "$cmd" -t "$t" || true
            done < <(sudo "$cmd" -t "$t" -S 2>/dev/null | grep -E '^-A ' \
                | awk -v p="$pat" '{ if ($2 !~ p) for (i=3;i<=NF;i++) if (($i=="-j"||$i=="-g") && $(i+1) ~ p) {print; break} }')
            for c in "${chains[@]}"; do sudo "$cmd" -t "$t" -F "$c" || true; done
            for c in "${chains[@]}"; do sudo "$cmd" -t "$t" -X "$c" || true; done
        done
    done
    local fam tbl
    while read -r fam tbl; do
        [ -n "$tbl" ] && { sudo nft delete table "$fam" "$tbl" || true; }
    done < <(command -v nft &>/dev/null && sudo nft list tables 2>/dev/null | awk '{print $2" "$3}' | grep -E "$(nft_pattern)" || true)
}

ASK_GROUP=false ASK_APPARMOR=""
plan_system() {
    local i
    while read -r i; do
        [ -n "$i" ] && plan 4 "Delete network interface $i" sudo ip link delete "$i"
    done < <(runtime_ifaces)

    if sudo -n true 2>/dev/null; then
        local chains tables
        chains=$(runtime_chains | awk '{print $3}' | sort -u | tr '\n' ' ')
        tables=$(runtime_nft_tables | tr '\n' ',')
        [ -n "$chains$tables" ] && plan 4 "Remove firewall chains/tables: ${chains}${tables%,}" remove_firewall_chains
    else
        # Only in a dry run: the real run asks for sudo first and lists them.
        note "Firewall chains not listed — reading iptables/nftables needs sudo (the real run checks them)"
    fi

    if [ "$rt" = "docker" ]; then
        # AppArmor profile written by setup-docker.sh for rootless Docker.
        local prof
        prof=$(get_state APPARMOR_PROFILE_BY_AI_ENGINEERING_LAB 2>/dev/null || true)
        if [ -n "$prof" ] && [ -f "$prof" ]; then
            plan 4 "Remove AppArmor profile $prof (added by setup-docker.sh)" remove_apparmor "$prof"
        else
            local f
            for f in /etc/apparmor.d/*rootlesskit*; do
                [ -f "$f" ] || continue
                # A package's own profile goes with the package purge.
                dpkg -S "$f" &>/dev/null && continue
                ASK_APPARMOR="$f"
            done
        fi

        # docker group: created by the docker-ce package.
        if getent group docker >/dev/null; then
            case "$(get_state DOCKER_GROUP_CREATED_BY_AI_ENGINEERING_LAB 2>/dev/null || true)" in
                yes) plan 4 "Delete the docker group (created when this project installed Docker)" sudo groupdel docker ;;
                no)
                    note "Kept the docker group — it existed before Docker was installed"
                    if [ "$(get_state DOCKER_GROUP_USER_ADDED_BY_AI_ENGINEERING_LAB 2>/dev/null || true)" = "yes" ] \
                       && in_docker_group "$ME"; then
                        plan 4 "Remove $ME from the docker group (added by setup-docker.sh)" sudo gpasswd -d "$ME" docker
                    fi ;;
                *) ASK_GROUP=true ;;
            esac
        fi
    fi

    # Lingering: only if this project turned it on and nothing else needs it.
    if [ -e "/var/lib/systemd/linger/$ME" ]; then
        if other_needs_linger; then
            note "Kept lingering — ${OTHER_NAME} is still installed and uses it"
        elif [ "$(get_state LINGER_ENABLED_BY_AI_ENGINEERING_LAB 2>/dev/null || true)" = "yes" ]; then
            plan 4 "Turn off lingering for $ME (enabled by this project)" sudo loginctl disable-linger "$ME"
        else
            note "Kept lingering — no record that this project enabled it"
        fi
    fi

    note "Not touched: /etc/subuid and /etc/subgid"
    return 0
}

remove_apparmor() {
    sudo apparmor_parser -R "$1" 2>/dev/null || true
    sudo rm -f "$1"
}

# Questions about things the project can't prove it created. Kept unless
# the user says otherwise (and always kept with --yes).
resolve_questions() {
    local interactive=false
    can_ask && interactive=true
    if [ "$ASK_GROUP" = true ]; then
        if [ "$interactive" = true ] && ui_confirm "The docker group exists, but there's no record of whether it was there before Docker. Delete it?" "No"; then
            plan 4 "Delete the docker group (you chose to)" sudo groupdel docker
        else
            note "Kept the docker group — no record of who created it$([ "$mode" = "dry-run" ] && echo " (you'll be asked)")"
        fi
    fi
    if [ -n "$ASK_APPARMOR" ]; then
        if [ "$interactive" = true ] && ui_confirm "Found AppArmor profile $ASK_APPARMOR with no record of who added it. Remove it?" "No"; then
            plan 4 "Remove AppArmor profile $ASK_APPARMOR (you chose to)" remove_apparmor "$ASK_APPARMOR"
        else
            note "Kept AppArmor profile $ASK_APPARMOR — no record that this project added it$([ "$mode" = "dry-run" ] && echo " (you'll be asked)")"
        fi
    fi
    return 0
}

# ──────────────────────────────────────────────────────────────
# Verification
# ──────────────────────────────────────────────────────────────

VERIFY_FAIL=0
check() {  # check <ok?> <label> [detail]
    if [ "$1" = true ]; then
        echo -e "  ${GREEN}✓${NC} $2"
        log "VERIFY ok: $2"
    else
        echo -e "  ${RED}✗${NC} $2${3:+ — $3}"
        log "VERIFY FAIL: $2 — ${3:-}"
        VERIFY_FAIL=$((VERIFY_FAIL + 1))
    fi
}

verify() {
    hash -r   # forget command paths cached before the packages were purged
    ui_section "Verification — ${RT_NAME}"
    local out

    out=$(command -v "$rt" "${rt}d" 2>/dev/null | tr '\n' ' ' || true)
    check "$([ -z "$out" ] && echo true || echo false)" "command -v $rt finds nothing" "$out"

    # Installed packages from the purge list (minus ones something else
    # still needs), plus any left in "config files" state.
    plan_packages >/dev/null
    local -a list
    if [ "$rt" = "podman" ]; then list=("${PODMAN_PURGE_PACKAGES[@]}"); else list=("${DOCKER_PURGE_PACKAGES[@]}"); fi
    local p rc_left=""
    for p in "${list[@]}"; do
        pkg_config_left "$p" && rc_left+="$p "
    done
    # plan_packages now lists rc packages too; show them only once.
    local -a inst=()
    for p in "${PURGE_PKGS[@]}"; do pkg_installed "$p" && inst+=("$p"); done
    PURGE_PKGS=("${inst[@]}")
    out="${PURGE_PKGS[*]}${rc_left:+ (config left: ${rc_left% })}"
    check "$([ -z "${out// /}" ] && echo true || echo false)" "No ${RT_NAME} packages installed (dpkg)" "$out"
    [ ${#KEPT_PKGS[@]} -gt 0 ] && echo -e "    ${DIM}(kept on purpose, still needed by other software: ${KEPT_PKGS[*]})${NC}"

    local upat='podman'
    [ "$rt" = "docker" ] && upat='docker|containerd'
    out=$(systemctl list-units --all --no-legend --plain 2>/dev/null | awk '{print $1}' | grep -E "$upat" | tr '\n' ' ' || true)
    check "$([ -z "$out" ] && echo true || echo false)" "No ${RT_NAME} system units or sockets" "$out"
    out=$(systemctl --user list-units --all --no-legend --plain 2>/dev/null | awk '{print $1}' | grep -E "$upat" | tr '\n' ' ' || true)
    check "$([ -z "$out" ] && echo true || echo false)" "No ${RT_NAME} user units or sockets" "$out"

    local d left=""
    if [ "$rt" = "podman" ]; then
        for d in /var/lib/containers /etc/containers /run/containers "$HOME/.local/share/containers" \
                 "$HOME/.cache/containers" "$RUN_USER_DIR/containers" "$RUN_USER_DIR/libpod"; do
            [ -e "$d" ] && left+="$d "
        done
        # Only the kept .env/.ai-engineering-lab.conf may remain there.
        while IFS= read -r d; do [ -n "$d" ] && left+="$d "; done < <(config_containers_left)
    else
        for d in /var/lib/docker /etc/docker /run/docker "$HOME/.docker" "$HOME/.local/share/docker" \
                 "$DOCKER_APT_SOURCE" "$DOCKER_APT_KEY" /etc/apt/sources.list.d/docker.list; do
            [ -e "$d" ] && left+="$d "
        done
        if ! containerd_kept; then
            [ -e /var/lib/containerd ] && left+="/var/lib/containerd "
        fi
    fi
    check "$([ -z "$left" ] && echo true || echo false)" "No ${RT_NAME} directories or files left" "$left"

    out=$(runtime_ifaces | tr '\n' ' ')
    check "$([ -z "$out" ] && echo true || echo false)" "No ${RT_NAME} network interfaces (ip link)" "$out"

    if sudo -n true 2>/dev/null; then
        out="$(runtime_chains | awk '{print $1"/"$2"/"$3}' | tr '\n' ' ')$(runtime_nft_tables | tr '\n' ' ')"
        check "$([ -z "$out" ] && echo true || echo false)" "No ${RT_NAME} iptables/nftables chains" "$out"
    else
        echo -e "  ${YELLOW}?${NC} iptables/nftables chains not checked (needs sudo — run with sudo access cached)"
    fi

    local ver
    ver=$(runtime_version "$rt")
    check "$([ -z "$ver" ] && echo true || echo false)" "Menu header: no ${RT_NAME} under Runtime, no ${RT_NAME} checks" "$ver"
    echo
    if [ "$VERIFY_FAIL" -eq 0 ]; then
        ui_success "${RT_NAME} is completely gone."
    else
        ui_error "${VERIFY_FAIL} check(s) failed — the items marked ✗ above are left.${LOG:+ Details in $LOG}"
        echo "    Run Remove runtime again (./scripts/uninstall-runtime.sh) to finish; each step skips what's already done."
    fi
}

# Clear the record only once verification passed. Otherwise RUNTIME= and the
# RUNTIME_REMOVAL_INCOMPLETE marker stay, so the menu keeps offering
# "Remove runtime" and a re-run finishes the job.
finish_removal() {
    if [ "$VERIFY_FAIL" -ne 0 ]; then
        echo "    RUNTIME=${rt} is kept until the removal is complete."
        log "Verification failed; RUNTIME=${rt} kept"
        return 1
    fi
    if [ "$(get_config_value RUNTIME 2>/dev/null || true)" = "$rt" ]; then
        unset_config_value RUNTIME
        log "Cleared RUNTIME=${rt}"
        if runtime_installed "$OTHER"; then
            ui_success "Cleared RUNTIME=${rt}. ${OTHER_NAME} is still installed — make it the active runtime:"
            echo "    ./ai-engineering-lab.sh (it asks) or ./scripts/switch-runtime.sh --activate ${OTHER}"
        else
            ui_success "Cleared RUNTIME=${rt}. \"Set up runtime\" offers Podman and Docker again."
        fi
    fi
    [ "$rt" = docker ] && unset_config_value DOCKER_MODE
    # Its install-state entries no longer apply.
    if [ "$rt" = "docker" ]; then
        unset_state DOCKER_GROUP_CREATED_BY_AI_ENGINEERING_LAB
        unset_state DOCKER_GROUP_USER_ADDED_BY_AI_ENGINEERING_LAB
        unset_state APPARMOR_PROFILE_BY_AI_ENGINEERING_LAB
    else
        unset_state PODMAN_INSTALLED_BY_AI_ENGINEERING_LAB
    fi
    [ -e "/var/lib/systemd/linger/$ME" ] || unset_state LINGER_ENABLED_BY_AI_ENGINEERING_LAB
    unset_state RUNTIME_REMOVAL_INCOMPLETE
    return 0
}

# ──────────────────────────────────────────────────────────────
# Main
# ──────────────────────────────────────────────────────────────

case "$mode" in
    dry-run) ui_header "Remove ${RT_NAME} (dry run)" ;;
    verify)  ui_header "Verify ${RT_NAME} is removed" ;;
    *)       ui_header "Remove ${RT_NAME}" ;;
esac

if [ "$mode" = "verify" ]; then
    verify
    [ "$VERIFY_FAIL" -eq 0 ]
    exit
fi

if [ "$mode" = "run" ]; then
    mkdir -p "$LOG_DIR"
    LOG="$LOG_DIR/uninstall-${rt}-$(date +%Y%m%d-%H%M%S).log"
    log "uninstall-runtime.sh --runtime $rt (user $ME, host $(hostname))"
    # Reading firewall rules and purging packages need sudo; ask once up front.
    sudo -v || { ui_error "This needs sudo."; exit 1; }
fi

ver=$(runtime_version "$rt")
over=$(runtime_version "$OTHER")
echo -e "  ${RT_NAME}: ${BOLD}${ver:-not installed}${NC}   ${DIM}${OTHER_NAME}: ${over:-not installed}${NC}"
echo

# 1. Dependents. The active runtime can't go while stacks run on it; the
# inactive one only holds stacks a switch left stopped, deleted with it.
if [ "$REMOVING_ACTIVE" = true ]; then
    mapfile -t deps < <(dependent_stacks)
else
    deps=()
    mapfile -t kept < <(kept_stacks)
    if [ ${#kept[@]} -gt 0 ]; then
        names=""
        for s in "${kept[@]}"; do names+="${STACK_NAMES[$s]}, "; done
        ui_warning "${RT_NAME} still holds stacks an earlier switch left stopped: ${names%, }."
        echo "    They and their volumes are deleted with ${RT_NAME}. The stacks on $(runtime_name "$ACTIVE_RT") (the active runtime) aren't touched."
        echo
        log "Stacks kept on inactive ${rt} (deleted with it): ${kept[*]}"
    fi
fi
if [ ${#deps[@]} -gt 0 ]; then
    names=""
    for s in "${deps[@]}"; do names+="${STACK_NAMES[$s]}, "; done
    ui_error "Project stacks still use ${RT_NAME}: ${names%, }."
    echo "    Remove them first: ./ai-engineering-lab.sh → Uninstall / Reset (or ./scripts/reset.sh)."
    log "BLOCKED: stacks installed: ${deps[*]}"
    exit 1
fi
echo -e "  ${GREEN}✓${NC} No project stacks depend on ${RT_NAME}"
echo

plan_stop
plan_packages
plan_files
plan_system
resolve_questions

# Reloading systemd alone isn't a change: with nothing else planned the
# server is already clean.
real_actions=0
for (( i=0; i<${#ACT_CMD[@]}; i++ )); do
    [[ "${ACT_CMD[$i]}" == reload_systemd* ]] || real_actions=$((real_actions + 1))
done

if [ "$real_actions" -eq 0 ]; then
    ui_success "Nothing to remove — ${RT_NAME} isn't on this server."
    for n in "${NOTES[@]}"; do echo -e "    ${DIM}${n}${NC}"; done
    echo
    if [ "$mode" = "run" ]; then
        # Verify, then clear the record so setup can choose a runtime again.
        verify
        finish_removal
        exit
    fi
    exit 0
fi

# Summary
if [ "$mode" = "dry-run" ]; then echo -e "  ${BOLD}Would do:${NC}"; else echo -e "  ${BOLD}Will do:${NC}"; fi
last=""
for (( i=0; i<${#ACT_CMD[@]}; i++ )); do
    if [ "${ACT_STEP[$i]}" != "$last" ]; then
        last="${ACT_STEP[$i]}"
        echo
        echo -e "  ${BOLD}${last}. ${STEP_NAMES[$last]}${NC}"
    fi
    echo "     • ${ACT_DESC[$i]}"
done
if [ ${#NOTES[@]} -gt 0 ]; then
    echo
    echo -e "  ${BOLD}Kept / not touched${NC}"
    for n in "${NOTES[@]}"; do echo "     • $n"; done
fi
echo

if [ "$mode" = "dry-run" ]; then
    ui_success "Dry run — nothing was changed."
    exit 0
fi

# Typed confirmation
if [ "$assume_yes" != true ]; then
    word="$rt"
    echo -e "  ${YELLOW}This permanently deletes ${RT_NAME} and ALL of its containers, images and volumes —"
    echo -e "  including any created outside this project. Type ${BOLD}${word}${NC}${YELLOW} to continue:${NC}"
    typed=""
    if [ "$HAS_GUM" = true ]; then
        typed=$(gum input --placeholder "$word" --width 30) || typed=""
    else
        read -rp "  > " typed || typed=""
    fi
    if [ "$typed" != "$word" ]; then
        echo "  Aborted — nothing was changed."
        log "Aborted at confirmation"
        exit 0
    fi
    echo
fi

# Execute. The marker says a removal is under way until verification passes.
log "Plan confirmed: ${#ACT_CMD[@]} actions"
set_state RUNTIME_REMOVAL_INCOMPLETE "$rt"
if [ "$rt" = "podman" ]; then
    stash_settings || { ui_error "Couldn't copy .env/.ai-engineering-lab.conf aside — nothing was removed."; exit 1; }
fi
failed=0
for (( i=0; i<${#ACT_CMD[@]}; i++ )); do
    echo -e "  ${CYAN}→${NC} ${ACT_DESC[$i]}"
    log "RUN: ${ACT_CMD[$i]}"
    if eval "${ACT_CMD[$i]}" >> "$LOG" 2>&1; then
        log "OK"
    else
        rc=$?
        log "FAILED (exit $rc)"
        echo -e "    ${YELLOW}! failed (exit $rc) — continuing; see the log${NC}"
        failed=$((failed + 1))
    fi
done
echo

# Put the settings back if a step skipped it (no-op when already done).
restore_settings_stash
trap - EXIT

verify
if [ "$failed" -gt 0 ] && [ "$VERIFY_FAIL" -eq 0 ]; then
    ui_warning "${failed} step(s) reported an error, but nothing of ${RT_NAME} is left (see the log)."
fi
# Verification decides: a step that failed but left nothing behind is fine.
rc=0
finish_removal || rc=1
echo -e "  ${DIM}Log: $LOG${NC}"
exit "$rc"
