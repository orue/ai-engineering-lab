#!/usr/bin/env bash
# lib-placement.sh — Where each stack goes when there are several servers, from
# every server's profile, and the ports they then need between them. Sourced by
# lib-ai-engineering-lab.sh. The rules are in docs/MULTI-SERVER.md.
# Its results are read by the scripts that source it, not here.
# shellcheck disable=SC2034

# One scan per server in the registry.
AI_ENGINEERING_LAB_SERVER_PROFILES="${AI_ENGINEERING_LAB_SERVER_PROFILES:-$HOME/.config/ai-engineering-lab/server-profiles}"

# Which stack calls which across servers: <caller> <called> <published port>.
CROSS_CALLS=(
    "llm postgres 5432"
    "jupyter llm 4000"
    "jupyter postgres 5432"
    "jupyter object-storage 3900"
    "langfuse postgres 5432"
    "langfuse object-storage 3900"
    "llm langfuse 3001"
    "pipelines postgres 5432"
    "pipelines llm 4000"
)

declare -A PLACE=()      # stack -> server, empty when nothing can take it
declare -A PLACE_WHY=()  # stack -> why there, or why nowhere

# Scan a server and keep its profile: this one directly, the others over SSH.
# Fails when it can't be reached or its answer isn't a profile.
fetch_server_profile() {
    local name="$1" file="$AI_ENGINEERING_LAB_SERVER_PROFILES/$1" tmp rc=0
    registry_field_ok name "$name" || return 1
    mkdir -p "$AI_ENGINEERING_LAB_SERVER_PROFILES" || return 1
    tmp=$(mktemp "$file.XXXXXX") || return 1
    if [ "$name" = "${THIS_SERVER:-}" ]; then
        (scan_server && server_profile_print) > "$tmp" || rc=1
    else
        server_ssh "$name" "cd ${SERVER_REPO[$name]} && ./scripts/scan-server.sh --profile" \
            < /dev/null > "$tmp" 2>/dev/null || rc=1
    fi
    if [ "$rc" = 0 ] && [ "$(server_profile_get format "$tmp" || true)" = "$SERVER_PROFILE_FORMAT" ] \
        && [[ "$(server_profile_get ram_total_mb "$tmp" || true)" =~ ^[0-9]+$ ]] \
        && mv "$tmp" "$file"; then
        return 0
    fi
    # An old scan would pass for the server as it is now.
    rm -f "$tmp" "$file"
    return 1
}

# Scan every server, a line for each. Fails when none could be scanned.
fetch_server_profiles() {
    local name any=1
    for name in "${SERVER_NAMES[@]}"; do
        if fetch_server_profile "$name"; then
            echo -e "  ${GREEN}✓${NC} $name: $(_place_summary "$AI_ENGINEERING_LAB_SERVER_PROFILES/$name")"
            any=0
            [ "$(server_profile_get stacks_installed "$AI_ENGINEERING_LAB_SERVER_PROFILES/$name" || true)" != unknown ] \
                || echo -e "    ${YELLOW}Couldn't tell which stacks are installed there:${NC} check their placement."
        else
            echo -e "  ${YELLOW}!${NC} $name: couldn't scan it (SSH, or an older repo there)"
        fi
    done
    return "$any"
}

_place_summary() {
    local gpu=""
    [ "$(server_profile_get gpu "$1" || true)" = nvidia ] && gpu=", NVIDIA GPU"
    echo "$(server_profile_get cpus "$1" || echo '?') CPUs, $(($(server_profile_get ram_total_mb "$1") / 1024)) GB RAM, $(server_profile_get arch "$1" || echo '?')$gpu"
}

# Fill PLACE and PLACE_WHY for every installable stack. A stack installed on a
# server, or already placed in the registry, stays; with PLACE_REBALANCE=true
# only an installed one does (a server whose installed stacks are unknown keeps
# what is placed on it). The rest go by tier (minimum, recommended, optional),
# largest first within a tier, to a server that can run it and has the RAM and
# disk left, preferring: a GPU for stacks that use one, then the server with the
# largest share of its RAM budget still free after the stack, so servers fill up
# evenly. Servers without a profile get nothing new.
propose_placement() {
    local name s file installed
    local -A budget=() ram_used=() disk=() cpus_of=() arch_of=() os_of=() gpu_of=() unknown=()
    PLACE=() PLACE_WHY=()

    for name in "${SERVER_NAMES[@]}"; do
        file="$AI_ENGINEERING_LAB_SERVER_PROFILES/$name"
        ram_used[$name]=0
        if [ ! -r "$file" ] || ! recommend_stacks "$file" "" ""; then continue; fi
        budget[$name]=$REC_BUDGET_MB
        cpus_of[$name]=$(_rec_num "$(server_profile_get cpus "$file" || true)" 1)
        disk[$name]=$(($(_rec_num "$(server_profile_get disk_free_storage_gb "$file" || true)" 1000000) - REC_DISK_RESERVE_GB))
        case "$(server_profile_get arch "$file" || true)" in
            x86_64 | amd64) arch_of[$name]=amd64 ;;
            aarch64 | arm64) arch_of[$name]=arm64 ;;
            *) arch_of[$name]=other ;;
        esac
        os_of[$name]=$(server_profile_get os_supported "$file" || true)
        gpu_of[$name]=$(server_profile_get gpu "$file" || true)
        installed=$(server_profile_get stacks_installed "$file" || true)
        [ "$installed" != unknown ] || unknown[$name]=1
        for s in "${PLACEABLE_STACKS[@]}"; do
            [[ ",$installed," == *",$s,"* ]] || continue
            [ -z "${PLACE[$s]:-}" ] || continue
            PLACE[$s]=$name PLACE_WHY[$s]="installed there"
        done
    done

    for s in "${PLACEABLE_STACKS[@]}"; do
        if [ -z "${PLACE[$s]:-}" ] && [ -n "${STACK_SERVER[$s]:-}" ] \
            && { [ "${PLACE_REBALANCE:-false}" != true ] || [ -n "${unknown[${STACK_SERVER[$s]}]:-}" ] \
                || [ -z "${budget[${STACK_SERVER[$s]}]:-}" ]; }; then
            PLACE[$s]=${STACK_SERVER[$s]} PLACE_WHY[$s]="already placed there"
        fi
        # An external provider is on no server, unless Garage is still installed.
        if stack_external "$s" && [ "${PLACE_WHY[$s]:-}" != "installed there" ]; then
            PLACE[$s]="" PLACE_WHY[$s]="external S3 provider"
        fi
        name=${PLACE[$s]:-}
        [ -n "$name" ] || continue
        ram_used[$name]=$((ram_used[$name] + ${STACK_RAM_MB[$s]}))
    done

    # Minimum tier first, then recommended, then optional, so an optional stack
    # never takes the room a core one needs; largest first within a tier.
    local order rank
    order=$(for s in "${PLACEABLE_STACKS[@]}"; do
        [ -n "${PLACE[$s]:-}" ] || stack_external "$s" && continue
        case $(stack_tier "$s") in
            minimum) rank=0 ;;
            recommended) rank=1 ;;
            *) rank=2 ;;
        esac
        echo "$rank ${STACK_RAM_MB[$s]} $s"
    done | sort -s -k1,1n -k2,2nr | cut -d' ' -f2-)

    local ram lite best best_key key left os_ok arch gpu uses_gpu share
    while read -r ram s; do
        [ -n "$s" ] || continue
        best="" lite=false
        while true; do
            best_key=""
            for name in "${SERVER_NAMES[@]}"; do
                [ -n "${budget[$name]:-}" ] || continue
                os_ok=${os_of[$name]} arch=${arch_of[$name]} gpu=${gpu_of[$name]}
                [ -z "$(_rec_unsupported "$s")" ] || continue
                [ "${cpus_of[$name]}" -ge "${STACK_MIN_CPU[$s]:-1}" ] || continue
                left=$((budget[$name] - ram_used[$name]))
                [ "$ram" -le "$left" ] && [ "${STACK_DISK_GB[$s]:-0}" -le "${disk[$name]}" ] || continue
                uses_gpu=0
                [ "${STACK_GPU[$s]:-none}" != none ] && [ "$gpu" = nvidia ] && uses_gpu=1
                # Per mille of this server's budget left once the stack is on it.
                share=$(((left - ram) * 1000 / budget[$name]))
                key=$(printf '%d%04d' "$uses_gpu" "$share")
                # The first server in the registry wins a tie.
                if [[ "$key" > "$best_key" ]]; then best=$name best_key=$key; fi
            done
            # Nowhere in full: try the smaller form, if the stack has one.
            [ -z "$best" ] && [ "$lite" = false ] && [ -n "${STACK_LITE_RAM_MB[$s]:-}" ] || break
            lite=true ram=${STACK_LITE_RAM_MB[$s]}
        done
        if [ -z "$best" ]; then
            PLACE[$s]="" PLACE_WHY[$s]="no scanned server can take it"
            continue
        fi
        PLACE[$s]=$best
        ram_used[$best]=$((ram_used[$best] + ram))
        disk[$best]=$((disk[$best] - ${STACK_DISK_GB[$s]:-0}))
        if [[ "$best_key" == 1* ]]; then PLACE_WHY[$s]="has the GPU"
        else PLACE_WHY[$s]="most room left ($((10#${best_key:1} / 10))% of its budget free after)"
        fi
        [ "$lite" = false ] || PLACE_WHY[$s]+=", smaller form"
    done <<< "$order"
}

# After propose_placement.
placement_overview() {
    local s
    for s in "${PLACEABLE_STACKS[@]}"; do
        printf '  %-34s %-16s ' "${STACK_NAMES[$s]}" "${PLACE[$s]:-not placed}"
        echo -e "${DIM}${PLACE_WHY[$s]:-}${NC}"
    done
}

# What each server's RAM budget is against what is placed on it, from the saved
# scans: one line per server, then advice when a server is over. "proposal"
# reads PLACE (after propose_placement) instead of the registry. Sets
# LOAD_FREE_MAX_MB / LOAD_FREE_MAX_SERVER (the most RAM free on one server) and
# LOAD_UNSCANNED (servers whose room is unknown) for the install menus. A server
# with no saved scan uses its own profile when it is this one; with
# PLACEMENT_FETCH_MISSING=true another one is scanned over SSH. Fails when no
# server has a scan.
placement_load_overview() {
    local from="${1:-registry}" name s file srv used budget free mark any=1
    local -a crowded=()
    LOAD_FREE_MAX_MB="" LOAD_FREE_MAX_SERVER="" LOAD_UNSCANNED=""
    echo -e "  ${BOLD}RAM planned per server${NC}"
    for name in "${SERVER_NAMES[@]}"; do
        mark=""
        [ "$name" != "${THIS_SERVER:-}" ] || mark="  ← this server"
        file="$AI_ENGINEERING_LAB_SERVER_PROFILES/$name"
        if [ ! -r "$file" ]; then
            if [ "$name" = "${THIS_SERVER:-}" ] && [ "$(server_profile_status)" = ok ]; then
                file="$AI_ENGINEERING_LAB_PROFILE"
            elif [ "${PLACEMENT_FETCH_MISSING:-false}" = true ]; then
                fetch_server_profile "$name" >/dev/null 2>&1 || true
            fi
        fi
        if [ ! -r "$file" ] || ! budget=$(recommend_stacks "$file" "" "" >/dev/null 2>&1 && echo "$REC_BUDGET_MB"); then
            echo -e "    $(printf '%-14s' "$name") ${DIM}not scanned: its room is unknown${mark}${NC}"
            LOAD_UNSCANNED+="${LOAD_UNSCANNED:+ }$name"
            continue
        fi
        any=0 used=0
        for s in "${PLACEABLE_STACKS[@]}"; do
            if [ "$from" = proposal ]; then srv=${PLACE[$s]:-}; else srv=${STACK_SERVER[$s]:-}; fi
            [ "$srv" = "$name" ] && used=$((used + ${STACK_RAM_MB[$s]}))
        done
        free=$((budget - used))
        if [ "$free" -lt 0 ]; then
            echo -e "    ${RED}$(printf '%-14s %s of %s GB' "$name" "$(_gb "$used")" "$(_gb "$budget")")  over by $(_gb $((-free))) GB${NC}${mark}"
            crowded+=("$name")
        else
            echo -e "    $(printf '%-14s %s of %s GB' "$name" "$(_gb "$used")" "$(_gb "$budget")")  ${GREEN}$(_gb "$free") GB free${NC}${mark}"
        fi
        if [ -z "$LOAD_FREE_MAX_MB" ] || [ "$free" -gt "$LOAD_FREE_MAX_MB" ]; then
            LOAD_FREE_MAX_MB=$free LOAD_FREE_MAX_SERVER=$name
        fi
    done
    if [ "$any" = 1 ]; then LOAD_FREE_MAX_MB="" LOAD_FREE_MAX_SERVER=""; return 1; fi
    if [ -n "$LOAD_UNSCANNED" ]; then
        echo -e "  ${DIM}Scan ${LOAD_UNSCANNED} from Set up multi-server mode to see its room.${NC}"
    fi
    if [ ${#crowded[@]} -gt 0 ]; then
        echo -e "  ${YELLOW}More is placed on ${crowded[*]} than its RAM holds, so not all of it can be installed there.${NC}"
        echo "  Set up multi-server mode → place stacks → Spread the stacks that aren't installed yet."
    fi
    return 0
}

# MB as GB with one decimal.
_gb() { echo "$(($1 * 10 / 1024 / 10)).$(($1 * 10 / 1024 % 10))"; }

# The ports the registry's layout needs between servers, one per line:
# "<server that listens> <server that calls> <port>".
cross_server_ports() {
    local call from to port
    for call in "${CROSS_CALLS[@]}"; do
        read -r from to port <<< "$call"
        from=${STACK_SERVER[$from]:-} to=${STACK_SERVER[$to]:-}
        [ -n "$from" ] && [ -n "$to" ] && [ "$from" != "$to" ] || continue
        echo "$to $from $port"
    done | sort -u
    cross_monitoring_ports
}

# The agent on every server is scraped by Prometheus and pushes logs to Loki,
# on whichever server monitoring is placed.
cross_monitoring_ports() {
    local m=${STACK_SERVER[monitoring]:-} name port
    [ -n "$m" ] || return 0
    for name in "${SERVER_NAMES[@]}"; do
        [ "$name" != "$m" ] || continue
        for port in 9100 9180; do echo "$name $m $port"; done
        echo "$m $name 3100"
    done
}

# The IPv4 address a firewall rule can name for a server, or fails.
_server_ipv4() {
    local addr="${SERVER_ADDR[$1]}"
    if ! _ipv4_valid "$addr"; then
        addr=$(getent ahostsv4 "$addr" 2>/dev/null | awk 'NR == 1 { print $1 }')
        _ipv4_valid "$addr" || return 1
    fi
    case "$addr" in 127.*) return 1 ;; esac
    echo "$addr"
}

# The ufw arguments for one rule: from one server's address to one port only.
_cross_rule() { # <caller address> <port> <caller name>
    echo "allow from $1 to any port $2 proto tcp comment 'ai-engineering-lab: from $3'"
}

# Show the ports needed between servers, offer to open this server's, and print
# the commands for the others (sudo there needs a terminal of its own).
offer_cross_server_ports() {
    local lines to from port addr mine=() others=""
    lines=$(cross_server_ports)
    [ -n "$lines" ] || { echo "  No stack needs another server: nothing to open between them."; return 0; }
    echo "Ports needed between the servers:"
    while read -r to from port; do
        echo "  $from → $to port $port"
        if ! addr=$(_server_ipv4 "$from"); then
            echo -e "    ${YELLOW}!${NC} ${SERVER_ADDR[$from]} isn't an address a firewall rule can name: add it by hand"
        elif [ "$to" = "${THIS_SERVER:-}" ]; then
            mine+=("$addr $port $from")
        else
            others+="  on $to:  sudo ufw $(_cross_rule "$addr" "$port" "$from")"$'\n'
        fi
    done <<< "$lines"
    echo
    echo -e "${DIM}These allow only the other server's address. A cloud firewall is separate, and"
    echo -e "Docker's published ports bypass UFW. Services must also listen where the others"
    echo -e "reach this server: ./scripts/network-access.sh. Use a private network or VPN.${NC}"
    if [ "${#mine[@]}" -gt 0 ] && [ "$(publish_address)" = 127.0.0.1 ]; then
        ui_warning "This server publishes on 127.0.0.1 only: the others can't reach it until that changes."
    fi
    if [ -n "$others" ]; then
        echo
        printf '%s' "$others"
    fi
    [ "${#mine[@]}" -gt 0 ] || return 0
    command -v ufw > /dev/null 2>&1 || { echo; echo "  ufw isn't installed here: nothing to open on this server."; return 0; }
    echo
    ui_confirm "Add these ${#mine[@]} rule(s) to this server's firewall?" || return 0
    local rule
    for rule in "${mine[@]}"; do
        read -r addr port from <<< "$rule"
        sudo ufw allow from "$addr" to any port "$port" proto tcp comment "ai-engineering-lab: from $from" \
            || ui_warning "Couldn't add the rule for $from, port $port"
    done
}
