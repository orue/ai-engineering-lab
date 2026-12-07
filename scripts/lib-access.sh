#!/usr/bin/env bash
# lib-access.sh — Which address the stacks' ports are published on, and the
# passwords a new install starts with. Sourced by lib-ai-engineering-lab.sh.
#
# PUBLISH_ADDRESS in .ai-engineering-lab.conf:
#   unset      every interface (servers installed before this setting)
#   0.0.0.0    every interface, chosen
#   <IPv4>     only that address; 127.0.0.1 is this machine alone
# Containers reach each other over the shared network, so none of this affects
# how stacks on one server talk.

_ipv4_valid() {
    local o
    [[ "$1" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
    for o in "${BASH_REMATCH[@]:1}"; do [ $((10#$o)) -le 255 ] || return 1; done
}

publish_address() { get_config_value PUBLISH_ADDRESS 2>/dev/null || true; }

publishes_everywhere() {
    local addr
    addr=$(publish_address)
    [ -z "$addr" ] || [ "$addr" = 0.0.0.0 ]
}

# The address this machine itself reaches a published port on.
probe_host() {
    local addr
    addr=$(publish_address)
    case "$addr" in "" | 0.0.0.0 | 127.0.0.1) echo localhost ;; *) echo "$addr" ;; esac
}

# Fails on an unusable setting. Called before any definition is deployed, so a
# typo never leaves one publishing everywhere.
check_publish_address() {
    publishes_everywhere && return 0
    _ipv4_valid "$(publish_address)" && return 0
    ui_error "PUBLISH_ADDRESS=\"$(publish_address)\" isn't an IPv4 address. Fix it: ./scripts/network-access.sh"
    return 1
}

# Add the publish address to deployed definitions' port lines. Lines that
# already name an address are left alone.
apply_publish_address() {
    local addr
    publishes_everywhere && return 0
    check_publish_address || return 1
    addr=$(publish_address)
    sed -i -E \
        -e "s/^PublishPort=([0-9]+:[0-9]+)\$/PublishPort=$addr:\\1/" \
        -e "s/^([[:space:]]*- )\"([0-9]+:[0-9]+)\"\$/\\1\"$addr:\\2\"/" "$@"
}

# "public" when the machine may be reachable from the internet, else "lan".
# Clouds often put a server behind NAT with only a private address, so every
# virtual machine counts. A home server's global IPv6 behind its router
# doesn't. Reads the server profile.
server_exposure() {
    local provider
    provider=$(server_profile_get provider || true)
    if [ -n "$(server_profile_get public_ipv4 || true)" ] || [ "$provider" != bare-metal ] \
        || [ -z "$(server_profile_get private_ips || true)" ]; then
        echo public
    else
        echo lan
    fi
}

# The private addresses ports could be published on, Tailscale first.
private_addresses() {
    local ts ip
    local -a ips
    ts=$(server_profile_get tailscale_ip || true)
    [ -z "$ts" ] || echo "$ts"
    IFS=',' read -ra ips <<< "$(server_profile_get private_ips || true)"
    for ip in "${ips[@]}"; do [ "$ip" = "$ts" ] || echo "$ip"; done
}

# The default for a new install. With several servers the others have to reach
# these ports: the private address the server list names, if there is one.
default_publish_address() {
    local ip
    [ "$(server_exposure)" = public ] || { echo 0.0.0.0; return 0; }
    load_config 2>/dev/null || true
    if [ "${DEPLOYMENT_MODE:-single}" = multi ] && [ -n "${THIS_SERVER:-}" ]; then
        for ip in $(private_addresses); do
            if [ "$ip" = "${SERVER_ADDR[$THIS_SERVER]:-}" ]; then echo "$ip"; return 0; fi
        done
    fi
    echo 127.0.0.1
}

# Is any stack deployed, on either runtime, running or not?
lab_has_deployments() {
    local stack f qdir="${QUADLET_DIR:-$AI_ENGINEERING_LAB_SETTINGS_DIR}"
    local -a files
    for stack in "${STACK_ORDER[@]}"; do
        [ ! -d "$COMPOSE_DEPLOY_DIR/$stack" ] || return 0
        [ -z "$(ls -A "$AI_ENGINEERING_LAB_PARKED_DIR/podman/$stack" 2>/dev/null)" ] || return 0
        IFS=',' read -ra files <<< "${STACK_QUADLETS[$stack]}"
        for f in "${files[@]}"; do
            [[ "$f" == *.container ]] && [ -f "$qdir/$f" ] && return 0
        done
    done
    return 1
}

# Before the first install on a server: choose and record the publish address.
# Servers that already have stacks keep what they have until the user changes
# it (network-access.sh).
ensure_publish_address() {
    local addr
    [ -z "$(publish_address)" ] || return 0
    [ "${AI_ENGINEERING_LAB_IN_SWITCH:-}" != 1 ] || return 0
    lab_has_deployments && return 0
    ensure_server_profile 2>/dev/null || true
    addr=$(default_publish_address)
    if [ "$addr" != 0.0.0.0 ]; then
        echo
        ui_warning "This server may be reachable from the internet, so ports are published on $addr only."
        echo "    Change it any time: menu → Network access, or ./scripts/network-access.sh"
    fi
    set_config_value PUBLISH_ADDRESS "$addr"
}

# How to reach what is published, and what else guards (or doesn't) the ports.
access_hint() {
    local addr exposure=""
    addr=$(publish_address)
    [ "$(server_profile_status)" != missing ] && exposure=$(server_exposure)
    case "$addr" in
        127.0.0.1)
            echo "  Ports answer only on this server. From your computer, tunnel the ones you need:"
            echo "    ssh -L 8090:127.0.0.1:8090 -L 8888:127.0.0.1:8888 ${USER:-user}@<this server>" ;;
        "" | 0.0.0.0)
            if [ "$exposure" = public ]; then
                ui_warning "Ports are published on every interface of a server that may face the internet."
                echo "    Restrict them: menu → Network access"
                ! is_docker || echo "    UFW doesn't stop this: Docker's published ports bypass it."
            fi ;;
        *) echo "  Ports answer on $addr only: use that address instead of localhost." ;;
    esac
    if [ "$exposure" = public ]; then
        echo "  A cloud provider's firewall (security groups and the like) is separate from UFW."
        echo "  Don't open the lab's ports to the internet there."
    fi
}

# A password for a service that stores it on first start. A missing or
# changeme_ value is replaced while the volume doesn't exist yet; afterwards
# changing .env would change nothing, so it only warns.
# Usage: ensure_real_secret <key> <volume>
ensure_real_secret() {
    local key="$1" volume="$2" value
    value=$(get_env_value "$key" 2>/dev/null || true)
    [[ -z "$value" || "$value" == changeme* ]] || return 0
    # A runtime switch copies the old volume in afterwards, with its password.
    if [ "${AI_ENGINEERING_LAB_IN_SWITCH:-}" = 1 ] || engine volume inspect "$volume" &>/dev/null; then
        [ -z "$value" ] || ui_warning "$key is still the example password. Change it in the service, then in .env."
        return 0
    fi
    _write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" "$key" "$key=$(random_secret 24)" || return 1
    chmod 600 "$AI_ENGINEERING_LAB_ENV_FILE" 2>/dev/null || true
    echo "  Generated $key in .env"
}
