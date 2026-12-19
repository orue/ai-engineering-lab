#!/usr/bin/env bash
# runtime-status.sh — Show both container runtimes side by side and flag
# anything that breaks the one-active-runtime rule. Changes nothing.
#
# Usage: ./scripts/runtime-status.sh
#
# For Podman and Docker: installed (version), active (RUNTIME= in
# .ai-engineering-lab.conf), running, enabled at boot (which units), running
# containers, volumes, and Podman's quadlet files. Then the conflict checks:
# both runtimes running containers, the inactive one running or starting at
# boot, Podman's podman-docker shim, a DOCKER_HOST the lab didn't set.
#
# Exit status: 0 = no conflict (warnings may be shown), 1 = both runtimes
# run containers. See docs/CONTAINER-RUNTIME.md#checking-the-runtimes.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"
export PROJECT_DIR QUADLET_DIR

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh" || { echo "Couldn't load scripts/lib-ai-engineering-lab.sh" >&2; exit 1; }

case "${1:-}" in
    "") ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) ui_error "Unknown option: $1"; exit 1 ;;
esac

ui_header "Container runtime status"

# Rootful Docker without the docker group needs sudo to count containers;
# ask once up front rather than showing "?".
if runtime_installed docker && runtime_running docker && [ "$(recorded_docker_mode)" = rootful ] \
    && [ -S /var/run/docker.sock ] && [ ! -w /var/run/docker.sock ] && ! sudo -n true 2>/dev/null && [ -t 0 ]; then
    echo -e "  ${DIM}Docker needs sudo to list its containers.${NC}"
    sudo -v || true
    echo
fi

# Project quadlets (by file name) vs. everything else in the quadlet dirs.
project_quadlets() {
    local stack f n=0
    local -a files
    for stack in "${STACK_ORDER[@]}"; do
        IFS=',' read -ra files <<< "${STACK_QUADLETS[$stack]}"
        for f in "${files[@]}"; do
            [[ "$f" == *.container ]] && [ -f "$QUADLET_DIR/$f" ] && n=$((n + 1))
        done
    done
    echo "$n"
}

units_text() {  # units_text <"scope unit" lines> → "docker.service, docker.socket"
    local out=""
    local scope unit
    while read -r scope unit; do
        [ -n "$unit" ] || continue
        [ "$scope" = system ] && [ "$unit" = podman.socket ] && unit="podman.socket (system)"
        out+="$unit, "
    done <<< "$1"
    echo "${out%, }"
}

declare -A ROW
for rt in podman docker; do
    ver=$(runtime_version "$rt")
    if [ -z "$ver" ]; then
        ROW[$rt,installed]="no"
        continue
    fi
    label="$ver"
    [ "$rt" = docker ] && label+=" ($(recorded_docker_mode))"
    ROW[$rt,installed]="yes, $label"
    if [ "$AI_ENGINEERING_LAB_RUNTIME" = "$rt" ]; then ROW[$rt,active]="yes"; else ROW[$rt,active]="no"; fi
    running=$(units_text "$(runtime_active_units "$rt")")
    ROW[$rt,running]="${running:-no}"
    enabled=$(units_text "$(runtime_enabled_units "$rt")")
    ROW[$rt,boot]="${enabled:-no}"
    c=$(runtime_container_count "$rt")
    v=$(runtime_volume_count "$rt")
    if [ -z "$c" ]; then
        if [ "$rt" = docker ] && [ "$(runtime_status_of docker)" = daemon-down ]; then
            ROW[$rt,containers]="0 (daemon stopped)"
            ROW[$rt,volumes]="? (daemon stopped)"
        else
            ROW[$rt,containers]="? (can't query)"
            ROW[$rt,volumes]="?"
        fi
    else
        ROW[$rt,containers]="$c running"
        ROW[$rt,volumes]="$v"
    fi
done

# Quadlets: Podman's only, but they're files, so show them even without Podman.
q=""
while read -r n dir; do
    [ -n "$dir" ] && q+="$n in ${dir/#$HOME/\~}, "
done < <(quadlet_counts)
q="${q%, }"
pq=$(project_quadlets)
[ "$pq" -gt 0 ] && q+=" ($pq from this project)"
ROW[podman,quadlets]="${q:-none}"
parked=$({ find "$AI_ENGINEERING_LAB_PARKED_DIR/podman" -mindepth 1 -maxdepth 1 -type d 2>/dev/null || true; } | wc -l)
[ "${parked// /}" -gt 0 ] && ROW[podman,quadlets]+="; ${parked// /} stack(s) parked by a switch"
ROW[docker,quadlets]="—"

# The Podman column is as wide as its longest value.
W=8
for k in installed active running boot containers volumes quadlets; do
    v="${ROW[podman,$k]:-—}"
    [ ${#v} -gt "$W" ] && W=${#v}
done
row() {  # row <label> <key>
    printf "  %-17s %-*s  %s\n" "$1" "$W" "${ROW[podman,$2]:-—}" "${ROW[docker,$2]:-—}"
}
printf "  %b%-17s %-*s  %s%b\n" "$BOLD" "" "$W" "Podman" "Docker" "$NC"
row "Installed" installed
row "Active (RUNTIME=)" active
row "Running" running
row "Enabled at boot" boot
row "Containers" containers
row "Volumes" volumes
row "Quadlet files" quadlets
echo
if runtime_chosen; then
    echo -e "  Active runtime: ${BOLD}$(runtime_name "$AI_ENGINEERING_LAB_RUNTIME")${NC} (RUNTIME=${AI_ENGINEERING_LAB_RUNTIME} in ${AI_ENGINEERING_LAB_CONF/#$HOME/\~})"
else
    echo "  No active runtime recorded yet (set one up: ./ai-engineering-lab.sh → Container runtime → Set up runtime)."
fi
echo

# ── Conflict checks ──
ui_section "Checks"
conflict=false
problems=0
for rt in podman docker; do
    runtime_installed "$rt" || continue
    [ "$AI_ENGINEERING_LAB_RUNTIME" = "$rt" ] && continue
    names=$(runtime_running_names "$rt")
    if [ -n "$names" ] && runtime_chosen; then
        n_active=$(runtime_container_count "$AI_ENGINEERING_LAB_RUNTIME")
        if [ "${n_active:-0}" -gt 0 ]; then
            ui_error "Both runtimes run containers. $(runtime_name "$rt") (inactive): $(echo "$names" | paste -sd' ' -)"
            conflict=true
        else
            ui_warning "$(runtime_name "$rt") isn't the active runtime but runs containers: $(echo "$names" | paste -sd' ' -)"
        fi
        echo "    Stop it: $(runtime_stop_hint "$rt")"
        problems=$((problems + 1))
    elif runtime_running "$rt"; then
        ui_warning "$(runtime_name "$rt") is running but isn't the active runtime. Stop it: $(runtime_stop_hint "$rt")"
        problems=$((problems + 1))
    elif runtime_boot_enabled "$rt"; then
        ui_warning "$(runtime_name "$rt") isn't the active runtime but starts at boot. Disable it: $(runtime_stop_hint "$rt")"
        problems=$((problems + 1))
    else
        ui_success "$(runtime_name "$rt") (inactive) is stopped and disabled at boot"
    fi
done
if runtime_chosen && runtime_installed "$AI_ENGINEERING_LAB_RUNTIME"; then
    if runtime_running "$AI_ENGINEERING_LAB_RUNTIME"; then
        ui_success "$(runtime_name "$AI_ENGINEERING_LAB_RUNTIME") (active) is running"
    else
        ui_warning "$(runtime_name "$AI_ENGINEERING_LAB_RUNTIME") (active) isn't running. Start it: $(runtime_wake_hint "$AI_ENGINEERING_LAB_RUNTIME")"
        problems=$((problems + 1))
    fi
    if ! runtime_boot_enabled "$AI_ENGINEERING_LAB_RUNTIME"; then
        ui_warning "$(runtime_name "$AI_ENGINEERING_LAB_RUNTIME") (active) doesn't start at boot. Enable it: $(runtime_wake_hint "$AI_ENGINEERING_LAB_RUNTIME")"
        problems=$((problems + 1))
    fi
fi
if [ "$AI_ENGINEERING_LAB_RUNTIME" = docker ] && [ -n "$(quadlet_counts)" ]; then
    ui_warning "Podman quadlets would start containers at boot while Docker is active: $(quadlet_counts | awk '{print $2}' | paste -sd' ' -)"
    problems=$((problems + 1))
fi
warn_out=$(runtime_conflict_warnings 2>&1)
if [ -n "$warn_out" ]; then
    echo "$warn_out"
    problems=$((problems + 1))
else
    ui_success "\`docker\` isn't Podman's shim, and DOCKER_HOST isn't redirecting it"
fi
if switch_pending; then
    ui_warning "A runtime switch didn't finish. Roll it back: ./scripts/switch-runtime.sh --rollback"
    problems=$((problems + 1))
fi
echo
if [ "$problems" -eq 0 ]; then
    ui_success "One active runtime — nothing to fix."
else
    echo -e "  ${DIM}Why this matters, and how to fix each one: docs/CONTAINER-RUNTIME.md${NC}"
fi
[ "$conflict" = true ] && exit 1
exit 0
