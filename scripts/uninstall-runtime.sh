#!/usr/bin/env bash
# uninstall-runtime.sh — Completely remove Podman or Docker from this server:
# containers and data, packages, leftover files, network interfaces and
# firewall chains, and the system changes this project made for it. Ends by
# verifying that no trace is left.
#
# Usage: ./scripts/uninstall-runtime.sh [--runtime podman|docker] [options]
#   --runtime        Defaults to this project's runtime (RUNTIME= in .homelab.conf).
#                    Only that runtime can be uninstalled; the other one, if
#                    installed, is not this project's and is left alone. With no
#                    runtime recorded, any installed one can be picked.
#   --dry-run        Show everything that would be removed, change nothing
#   --verify         Only run the verification checks
#   --yes            No questions or typed confirmation; items the project
#                    can't prove it created (lingering, docker group, ...) are kept
#   --keep-settings  Keep .env and .homelab.conf (a Podman uninstall would
#                    otherwise back them up and delete them with ~/.config/containers)
#
# Every action is logged to ~/.local/state/homelab/logs/. Safe to re-run: on
# a clean server it changes nothing and the verification still passes.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh"

rt=""
mode="run"            # run | dry-run | verify
assume_yes=false
keep_settings=false
while [ $# -gt 0 ]; do
    case "$1" in
        --runtime) rt="${2:-}"; shift ;;
        --runtime=*) rt="${1#*=}" ;;
        --dry-run|-n) mode="dry-run" ;;
        --verify) mode="verify" ;;
        --yes|-y) assume_yes=true ;;
        --keep-settings) keep_settings=true ;;
        -h|--help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) ui_error "Unknown option: $1"; exit 1 ;;
    esac
    shift
done
case "$rt" in
    podman|docker|"") ;;
    *) ui_error "--runtime must be podman or docker"; exit 1 ;;
esac
if runtime_chosen; then
    [ -n "$rt" ] || rt="$HOMELAB_RUNTIME"
    if [ "$rt" != "$HOMELAB_RUNTIME" ] && [ "$mode" = "run" ]; then
        ui_error "$(runtime_name "$rt") isn't this project's runtime — $(runtime_name "$HOMELAB_RUNTIME") is (RUNTIME=${HOMELAB_RUNTIME})."
        echo "    This project leaves other runtimes alone. Uninstall $(runtime_name "$rt") with apt yourself if you want it gone."
        exit 1
    fi
elif [ -z "$rt" ]; then
    choice=$(ui_choose "Uninstall which runtime?" "Podman" "Docker") || { echo "  Cancelled."; exit 0; }
    rt="${choice,,}"
fi

RT_NAME="${rt^}"
OTHER="docker"; [ "$rt" = "docker" ] && OTHER="podman"
OTHER_NAME="${OTHER^}"
ME="${USER:-$(id -un)}"
UID_NUM="$(id -u)"
RUN_USER_DIR="/run/user/${UID_NUM}"

# Act as the runtime being removed (this project's runtime, or — with none
# recorded — the one picked above).
HOMELAB_RUNTIME="$rt"
if [ "$rt" = "docker" ]; then DOCKER_MODE=$(detect_docker_mode); fi
apply_runtime_settings

# ──────────────────────────────────────────────────────────────
# Logging and the action plan
# ──────────────────────────────────────────────────────────────

LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/homelab/logs"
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

pkg_installed() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q "install ok installed"; }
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
    for p in "${list[@]}"; do pkg_installed "$p" && cands+=("$p"); done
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

SETTINGS_FILES=()
plan_files() {
    local -a dirs=() d
    if [ "$rt" = "podman" ]; then
        dirs=(/var/lib/containers /etc/containers /run/containers
              "$HOME/.local/share/containers" "$HOME/.config/containers" "$HOME/.cache/containers"
              "$RUN_USER_DIR/containers" "$RUN_USER_DIR/libpod")
        # Settings live in ~/.config/containers/systemd.
        local f
        for f in "$HOMELAB_ENV_FILE" "$HOMELAB_CONF"; do [ -f "$f" ] && SETTINGS_FILES+=("$f"); done
        if [ ${#SETTINGS_FILES[@]} -gt 0 ]; then
            if [ "$keep_settings" = true ]; then
                plan 3 "Keep .env/.homelab.conf (moved aside, put back after)" stash_settings
            else
                plan 3 "Back up .env/.homelab.conf to ~/homelab-runtime-backup-<time>/ (they live in ~/.config/containers)" backup_settings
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
        if ! printf '%s\n' "${KEPT_PKGS[@]}" | grep -qxE 'containerd(\.io)?'; then
            dirs+=(/var/lib/containerd /run/containerd)
        fi
    fi
    for d in "${dirs[@]}"; do
        if [ -e "$d" ] || [ -L "$d" ]; then
            plan 3 "Delete $d" sudo rm -rf "$d"
        fi
    done
    if [ "$rt" = "podman" ] && [ "$keep_settings" = true ] && [ ${#SETTINGS_FILES[@]} -gt 0 ]; then
        plan 3 "Put .env/.homelab.conf back" unstash_settings
    fi
    plan 3 "Reload systemd (system and user)" reload_systemd
    return 0
}

STASH_DIR=""
stash_settings() {
    STASH_DIR=$(mktemp -d)
    cp -p "${SETTINGS_FILES[@]}" "$STASH_DIR/"
}
unstash_settings() {
    [ -n "$STASH_DIR" ] || return 0
    mkdir -p "$QUADLET_DIR"
    cp -a "$STASH_DIR/." "$QUADLET_DIR/"
    rm -rf "$STASH_DIR"
    # The removed runtime is no longer this lab's runtime.
    if [ "$(get_config_value RUNTIME 2>/dev/null || true)" = "$rt" ]; then
        unset_config_value RUNTIME
        unset_config_value DOCKER_MODE
    fi
}
backup_settings() {
    local dir
    dir="$HOME/homelab-runtime-backup-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$dir"
    chmod 700 "$dir"
    cp -p "${SETTINGS_FILES[@]}" "$dir/"
    echo "Settings backed up to $dir"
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

ASK_LINGER=false ASK_GROUP=false ASK_APPARMOR=""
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
        prof=$(get_state APPARMOR_PROFILE_BY_HOMELAB 2>/dev/null || true)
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
            case "$(get_state DOCKER_GROUP_CREATED_BY_HOMELAB 2>/dev/null || true)" in
                yes) plan 4 "Delete the docker group (created when this project installed Docker)" sudo groupdel docker ;;
                no)
                    note "Kept the docker group — it existed before Docker was installed"
                    if [ "$(get_state DOCKER_GROUP_USER_ADDED_BY_HOMELAB 2>/dev/null || true)" = "yes" ] \
                       && id -nG "$ME" | grep -qw docker; then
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
        elif [ "$(get_state LINGER_ENABLED_BY_HOMELAB 2>/dev/null || true)" = "yes" ]; then
            plan 4 "Turn off lingering for $ME (enabled by this project)" sudo loginctl disable-linger "$ME"
        else
            ASK_LINGER=true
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
    local interactive=true
    [ "$assume_yes" = true ] || [ "$mode" != "run" ] && interactive=false
    if [ "$ASK_LINGER" = true ]; then
        if [ "$interactive" = true ] && ui_confirm "Lingering is on for $ME, but there's no record of who turned it on. Turn it off?" "No"; then
            plan 4 "Turn off lingering for $ME (you chose to)" sudo loginctl disable-linger "$ME"
        else
            note "Kept lingering — no record that this project enabled it$([ "$mode" = "dry-run" ] && echo " (you'll be asked)")"
        fi
    fi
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
        dpkg-query -W -f='${db:Status-Abbrev}' "$p" 2>/dev/null | grep -q '^rc' && rc_left+="$p "
    done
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
                 "$HOME/.config/containers" "$HOME/.cache/containers" "$RUN_USER_DIR/containers" "$RUN_USER_DIR/libpod"; do
            [ -e "$d" ] && left+="$d "
        done
    else
        for d in /var/lib/docker /etc/docker /run/docker "$HOME/.docker" "$HOME/.local/share/docker" \
                 "$DOCKER_APT_SOURCE" "$DOCKER_APT_KEY" /etc/apt/sources.list.d/docker.list; do
            [ -e "$d" ] && left+="$d "
        done
        if ! printf '%s\n' "${KEPT_PKGS[@]}" | grep -qxE 'containerd(\.io)?'; then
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
        ui_error "${VERIFY_FAIL} check(s) failed.${LOG:+ Details in $LOG}"
        echo "    Re-run this uninstall to finish it; each step skips what's already done."
    fi
}

# ──────────────────────────────────────────────────────────────
# Main
# ──────────────────────────────────────────────────────────────

case "$mode" in
    dry-run) ui_header "Uninstall ${RT_NAME} (dry run)" ;;
    verify)  ui_header "Verify ${RT_NAME} is uninstalled" ;;
    *)       ui_header "Uninstall ${RT_NAME}" ;;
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

# 1. Dependents
mapfile -t deps < <(dependent_stacks)
if [ ${#deps[@]} -gt 0 ]; then
    names=""
    for s in "${deps[@]}"; do names+="${STACK_NAMES[$s]}, "; done
    ui_error "Project stacks still use ${RT_NAME}: ${names%, }."
    echo "    Remove them first: ./homelab.sh → Uninstall / Reset (or ./scripts/reset.sh)."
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
        # Still clear the record, so setup can choose a runtime again.
        if [ "$(get_config_value RUNTIME 2>/dev/null || true)" = "$rt" ]; then
            unset_config_value RUNTIME
            unset_config_value DOCKER_MODE
            ui_success "Cleared RUNTIME=${rt} — run setup to choose this server's runtime again."
        fi
        verify; [ "$VERIFY_FAIL" -eq 0 ]; exit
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
    word="UNINSTALL ${RT_NAME^^}"
    echo -e "  ${YELLOW}This permanently deletes ${RT_NAME} and all of its data. Type ${BOLD}${word}${NC}${YELLOW} to continue:${NC}"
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

# Execute
log "Plan confirmed: ${#ACT_CMD[@]} actions"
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

# The removed runtime is no longer recorded as this lab's runtime, and its
# install-state entries no longer apply.
if [ -f "$HOMELAB_CONF" ] && [ "$(get_config_value RUNTIME 2>/dev/null || true)" = "$rt" ]; then
    unset_config_value RUNTIME
    unset_config_value DOCKER_MODE
fi
if [ "$rt" = "docker" ]; then
    unset_state DOCKER_GROUP_CREATED_BY_HOMELAB
    unset_state DOCKER_GROUP_USER_ADDED_BY_HOMELAB
    unset_state APPARMOR_PROFILE_BY_HOMELAB
else
    unset_state PODMAN_INSTALLED_BY_HOMELAB
fi
if [ ! -e "/var/lib/systemd/linger/$ME" ]; then unset_state LINGER_ENABLED_BY_HOMELAB; fi
if [ "$keep_settings" != true ] && [ "$rt" = "podman" ]; then
    for f in "${SETTINGS_FILES[@]}"; do [ -e "$f" ] && rm -f "$f"; done
fi

verify
if [ "$failed" -gt 0 ] && [ "$VERIFY_FAIL" -eq 0 ]; then
    ui_warning "${failed} step(s) reported an error, but nothing of ${RT_NAME} is left (see the log)."
fi
echo -e "  ${DIM}Log: $LOG${NC}"
# Verification decides: a step that failed but left nothing behind is fine.
[ "$VERIFY_FAIL" -eq 0 ]
