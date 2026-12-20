#!/usr/bin/env bats
# shellcheck disable=SC2016,SC2030,SC2031  # snippets expand in the library shell; bats subshells
# The server list follows installs and removals: save_placements, the
# mismatches between the list and what the servers run (placement_mismatches),
# the menu's install and remove steps, destroy.sh and servers.sh fix.
# ssh is a stub that answers as the servers under $REMOTES/<address>/ would.

load ../helpers

setup() {
    sandbox_setup
    no_stack_files
    export REMOTES="$BATS_TEST_TMPDIR/remotes"
    mkdir -p "$REMOTES"
    # A remote answers --print with its "servers" file, --probe with its "probe"
    # file and takes --receive into "received". A missing file, or for --receive
    # a missing $REMOTES/<address>, means no answer.
    stub ssh 'host=""
for a in "$@"; do case "$a" in *@*) host="${a#*@}" ;; esac; done
d="$REMOTES/$host"
case "${*: -1}" in
    *--print) [ -f "$d/servers" ] || exit 255; cat "$d/servers" ;;
    *--probe) [ -f "$d/probe" ] || exit 255; cat "$d/probe" ;;
    *--receive*) [ -d "$d" ] || exit 255; cat > "$d/received"; echo "updated" ;;
    *) exit 255 ;;
esac'
}

registry() { echo "$HOME/.config/ai-engineering-lab/servers"; }

# alpha (this machine) and beta, serial 4; beta has PostgreSQL.
two_servers() {
    write_conf 'THIS_SERVER="alpha"' 'DEPLOYMENT_MODE="multi"'
    mkdir -p "$(dirname "$(registry)")"
    printf '%s\n' 'serial 4' \
        'server alpha 10.0.0.1 ops /srv/lab' \
        'server beta 10.0.0.2 ops /srv/lab' \
        'stack postgres beta' > "$(registry)"
}
# alpha, beta and gamma, serial 4; beta has PostgreSQL.
three_servers() {
    two_servers
    printf '%s\n' 'serial 4' \
        'server alpha 10.0.0.1 ops /srv/lab' \
        'server beta 10.0.0.2 ops /srv/lab' \
        'server gamma 10.0.0.3 ops /srv/lab' \
        'stack postgres beta' > "$(registry)"
}

remote() {
    mkdir -p "$REMOTES/$1"
    if [ $# -gt 1 ]; then printf '%s\n' "${@:2}" > "$REMOTES/$1/servers"; fi
}
# beta with the same copy as here.
beta_current() { remote 10.0.0.2; cp "$(registry)" "$REMOTES/10.0.0.2/servers"; }
# probe <address> <line>... — what servers.sh --probe prints there.
probe() { mkdir -p "$REMOTES/$1"; printf '%s\n' "${@:2}" > "$REMOTES/$1/probe"; }
# beta answers its probe with these stack states: beta_says 'stack postgres stopped'...
beta_says() { probe 10.0.0.2 'serial 4' 'mode multi' 'this beta' 'runtime ok podman' "$@"; }

serial() { sed -n 's/^serial //p' "$(registry)"; }

servers() { bash "$REPO_ROOT/scripts/servers.sh" "$@" < /dev/null; }

# ── registry_multi_file ───────────────────────────────────────

@test "registry_multi_file: only with multi-server mode and a registry file" {
    two_servers
    run lib 'load_config; registry_multi_file && echo yes'
    assert_output "yes"
    rm "$(registry)"
    run lib 'load_config; registry_multi_file || echo no'
    assert_output "no"
}

# ── save_placements ───────────────────────────────────────────

@test "save_placements: places a stack, saves once and copies the list to the others" {
    two_servers
    beta_current
    run lib 'load_config; save_placements llm=alpha'
    assert_success
    assert_file_contains "$(registry)" "stack llm alpha"
    assert_file_contains "$(registry)" "stack postgres beta"
    assert_equal "$(serial)" 5
    assert_called "ops@10.0.0.2 cd /srv/lab && ./scripts/sync-servers.sh --receive beta"
}

@test "save_placements: an empty server takes the stack off the list" {
    two_servers
    beta_current
    run lib 'load_config; save_placements postgres='
    assert_success
    run grep -c "stack postgres" "$(registry)"
    assert_output "0"
    assert_equal "$(serial)" 5
}

@test "save_placements: several changes are one write" {
    two_servers
    beta_current
    run lib 'load_config; save_placements llm=alpha jupyter=beta postgres='
    assert_success
    assert_equal "$(serial)" 5
    assert_file_contains "$(registry)" "stack llm alpha"
    assert_file_contains "$(registry)" "stack jupyter beta"
}

@test "save_placements: nothing to change keeps the serial and says nothing" {
    two_servers
    local before; before=$(snapshot)
    run lib 'load_config; save_placements postgres=beta'
    assert_success
    assert_output ""
    assert_equal "$(snapshot)" "$before"
    refute_called "ssh"
}

@test "save_placements: per-server stacks are never placed" {
    two_servers
    local before; before=$(snapshot)
    run lib 'load_config; save_placements monitoring-agent=alpha'
    assert_success
    assert_output ""
    assert_equal "$(snapshot)" "$before"
}

@test "save_placements: refused while another server has a newer list" {
    two_servers
    remote 10.0.0.2 'serial 9' 'server alpha 10.0.0.1 ops /srv/lab' 'server beta 10.0.0.2 ops /srv/lab'
    local before; before=$(snapshot)
    run lib 'load_config; save_placements llm=alpha'
    assert_failure 1
    assert_output_contains "newer server list"
    assert_output_contains "The server list wasn't changed"
    assert_equal "$(snapshot)" "$before"
    refute_called "--receive"
}

@test "save_placements: a server that can't be reached still gets it later" {
    two_servers
    run lib 'load_config; save_placements llm=alpha'
    assert_success
    assert_equal "$(serial)" 5
    assert_file_contains "$(state_file)" "REGISTRY_UNSYNCED=beta"
}

@test "save_placements: starts from the list on disk, not the one loaded earlier" {
    two_servers
    remote 10.0.0.2 'serial 4' 'server alpha 10.0.0.1 ops /srv/lab' 'server beta 10.0.0.2 ops /srv/lab'
    run lib 'load_config
        printf "%s\n" "serial 5" "server alpha 10.0.0.1 ops /srv/lab" "server beta 10.0.0.2 ops /srv/lab" \
            "stack postgres beta" "stack llm beta" > "$AI_ENGINEERING_LAB_SERVERS"
        save_placements jupyter=alpha'
    assert_success
    assert_equal "$(serial)" 6
    assert_file_contains "$(registry)" "stack llm beta"
    assert_file_contains "$(registry)" "stack jupyter alpha"
}

@test "save_placements: an unknown server fails and leaves the file and memory alone" {
    two_servers
    beta_current
    local before; before=$(snapshot)
    run lib 'load_config; save_placements llm=nowhere || echo "failed"
        echo "[$(server_of_stack llm)] $REGISTRY_SERIAL"'
    assert_output_contains "failed"
    assert_output_contains "[] 4"
    assert_equal "$(snapshot)" "$before"
}

@test "save_placements: does nothing outside multi-server mode" {
    write_conf 'DEPLOYMENT_MODE="single"'
    run lib 'save_placements llm=alpha'
    assert_success
    assert_output ""
    [ ! -e "$(registry)" ]
}

# ── placement_mismatches ──────────────────────────────────────

# mm '<statements>' — placement_mismatches after those statements. Every
# server answered unless the statements say otherwise.
mm() {
    run lib 'load_config
PEER_ANSWERED[alpha]=1; PEER_ANSWERED[beta]=1; PEER_ANSWERED[gamma]=1
'"$1"'
placement_mismatches'
}

@test "placement_mismatches: running elsewhere, the placed server not installed: fixable" {
    three_servers
    mm 'PEER_STATE[beta:postgres]=not-installed; PEER_STATE[gamma:postgres]=running'
    assert_output "fixable postgres beta gamma"
}

@test "placement_mismatches: partial elsewhere counts as running" {
    three_servers
    mm 'PEER_STATE[beta:postgres]=not-installed; PEER_STATE[alpha:postgres]=partial'
    assert_output "fixable postgres beta alpha"
}

@test "placement_mismatches: not on the list, one server runs it, all answered: fixable" {
    three_servers
    mm 'PEER_STATE[alpha:llm]=not-installed; PEER_STATE[beta:llm]=running; PEER_STATE[gamma:llm]=not-installed'
    assert_output "fixable llm - beta"
}

@test "placement_mismatches: not on the list and a server didn't answer: unknown" {
    three_servers
    mm 'PEER_STATE[alpha:llm]=not-installed; PEER_STATE[beta:llm]=running; unset "PEER_ANSWERED[gamma]"'
    assert_output "unknown llm - beta"
}

@test "placement_mismatches: more than one server runs it, placed one not installed: several" {
    three_servers
    mm 'PEER_STATE[beta:postgres]=not-installed; PEER_STATE[alpha:postgres]=running; PEER_STATE[gamma:postgres]=partial'
    assert_output "several postgres beta alpha,gamma"
}

@test "placement_mismatches: more than one server runs it, none placed: several" {
    three_servers
    mm 'PEER_STATE[alpha:llm]=running; PEER_STATE[beta:llm]=running'
    assert_output "several llm - alpha,beta"
}

@test "placement_mismatches: the placed server has it and another runs it too: duplicate" {
    three_servers
    mm 'PEER_STATE[beta:postgres]=running; PEER_STATE[gamma:postgres]=running'
    assert_output "duplicate postgres beta beta,gamma"
    mm 'PEER_STATE[beta:postgres]=stopped; PEER_STATE[gamma:postgres]=running'
    assert_output "duplicate postgres beta gamma"
}

@test "placement_mismatches: the placed server can't be checked: unknown" {
    three_servers
    mm 'unset "PEER_ANSWERED[beta]"; PEER_STATE[gamma:postgres]=running'
    assert_output "unknown postgres beta gamma"
    mm 'PEER_STATE[beta:postgres]=unknown; PEER_STATE[gamma:postgres]=running'
    assert_output "unknown postgres beta gamma"
}

@test "placement_mismatches: the normal cases give no line" {
    three_servers
    # Placed and running there; placed and installed nowhere; only stopped elsewhere.
    mm 'PEER_STATE[beta:postgres]=running'
    assert_output ""
    mm 'PEER_STATE[beta:postgres]=not-installed; PEER_STATE[gamma:postgres]=not-installed'
    assert_output ""
    mm 'PEER_STATE[beta:postgres]=not-installed; PEER_STATE[gamma:postgres]=stopped'
    assert_output ""
    # A per-server stack runs everywhere and is never placed.
    mm 'PEER_STATE[alpha:monitoring-agent]=running; PEER_STATE[beta:monitoring-agent]=running'
    assert_output ""
}

@test "check_server_hint: prints nothing when the menu handled the list" {
    two_servers
    AI_ENGINEERING_LAB_PLACEMENT_HANDLED=1 run lib 'check_server_hint postgres'
    assert_success
    assert_output ""
}

@test "install: the menu hands the installer the handled flag, and only it" {
    two_servers
    beta_current
    sed -i 's/stack postgres beta/stack postgres alpha/' "$(registry)"
    cp "$(registry)" "$REMOTES/10.0.0.2/servers"
    install postgres
    assert_success
    assert_output_contains "HANDLED=1"
    assert_output_contains "AFTER="
    refute_output_contains "AFTER=1"
}

@test "check_server_hint: points to servers.sh fix and changes nothing" {
    two_servers
    local before; before=$(snapshot)
    run lib 'check_server_hint postgres'
    assert_success
    assert_output_contains "assigned to beta"
    assert_output_contains "./scripts/servers.sh fix"
    assert_equal "$(snapshot)" "$before"
}

# ── The menu: install ─────────────────────────────────────────
# install_stack_menu with its questions answered: the stack comes from
# $INSTALL_STACK, a pick of "What now?" from $WHAT_NOW (0 cancel, 1 separate
# copy), confirmations from $CONFIRM (y/n), and the installer exits $INSTALL_RC.

install() {  # install <stack>
    export INSTALL_STACK="$1"
    local defs
    defs=$(fns ai-engineering-lab.sh multi_server_menu default_int_trap run_guarded list_current_or_cancel \
        confirm_placement place_stack_here install_stack_menu)
    run lib "$defs"'
SCRIPT_DIR="$REPO_ROOT/scripts"
PICK=-1 WENT_BACK=false
prepare_install_runtime() { return 0; }
refresh_states() { :; }
load_recommendations() { return 1; }
stack_label() { echo "$1"; }
pick() {
    local i
    if [ "$1" = "Install which stack?" ]; then
        for i in "${!STACK_ORDER[@]}"; do
            [ "${STACK_ORDER[$i]}" = "$INSTALL_STACK" ] && PICK=$i
        done
        return 0
    fi
    echo "PICK $*"
    PICK=${WHAT_NOW:-0}
}
ui_confirm() { echo "ASK $1"; [ "${CONFIRM:-y}" = y ]; }
run_step() { echo "RUN $* HANDLED=${AI_ENGINEERING_LAB_PLACEMENT_HANDLED:-}"; STEP_RC=${INSTALL_RC:-0}; }
install_stack_menu
echo "AFTER=${AI_ENGINEERING_LAB_PLACEMENT_HANDLED:-}"'
}

@test "install: a stack placed on this server asks nothing and leaves the list" {
    two_servers
    sed -i 's/stack postgres beta/stack postgres alpha/' "$(registry)"
    local before; before=$(snapshot)
    install postgres
    assert_success
    assert_output_contains "RUN $REPO_ROOT/scripts/install-postgres.sh"
    refute_output_contains "ASK"
    assert_equal "$(snapshot)" "$before"
    refute_called "ssh"
}

@test "install: placed elsewhere and not installed there: asks, installs, then places it here" {
    two_servers
    beta_current
    beta_says 'stack postgres not-installed'
    install postgres
    assert_success
    assert_output_contains "isn't installed there"
    assert_output_contains "without any data that may have been kept"
    assert_output_contains "ASK Install it here and update the server list?"
    assert_output_contains "RUN $REPO_ROOT/scripts/install-postgres.sh"
    assert_file_contains "$(registry)" "stack postgres alpha"
    assert_equal "$(serial)" 5
}

@test "install: declining the question installs nothing and keeps the list" {
    two_servers
    beta_current
    beta_says 'stack postgres not-installed'
    local before; before=$(snapshot)
    CONFIRM=n install postgres
    assert_success
    assert_output_contains "Cancelled."
    refute_output_contains "RUN"
    assert_equal "$(snapshot)" "$before"
}

@test "install: the installer failing leaves the list alone" {
    two_servers
    beta_current
    beta_says 'stack postgres not-installed'
    INSTALL_RC=1 install postgres
    assert_success
    assert_output_contains "RUN"
    assert_file_contains "$(registry)" "stack postgres beta"
    assert_equal "$(serial)" 4
    refute_called "--receive"
}

@test "install: the installer cancelled with Ctrl+C leaves the list alone" {
    two_servers
    beta_current
    beta_says 'stack postgres not-installed'
    INSTALL_RC=130 install postgres
    assert_file_contains "$(registry)" "stack postgres beta"
    assert_equal "$(serial)" 4
}

@test "install: installed on the other server: Cancel points to Migrate and installs nothing" {
    two_servers
    beta_current
    beta_says 'stack postgres running'
    WHAT_NOW=0 install postgres
    assert_success
    assert_output_contains "Migrate a stack to another server"
    refute_output_contains "RUN"
    assert_file_contains "$(registry)" "stack postgres beta"
}

@test "install: installed on the other server: a separate copy leaves the list alone" {
    two_servers
    beta_current
    beta_says 'stack postgres stopped'
    local before; before=$(snapshot)
    WHAT_NOW=1 install postgres
    assert_success
    assert_output_contains "the list keeps pointing to beta"
    assert_output_contains "RUN"
    assert_equal "$(snapshot)" "$before"
}

@test "install: the other server doesn't answer: Install anyway, list unchanged" {
    two_servers
    beta_current
    local before; before=$(snapshot)
    install postgres
    assert_success
    assert_output_contains "couldn't be checked"
    assert_output_contains "./scripts/servers.sh fix"
    assert_output_contains "ASK Install anyway?"
    assert_output_contains "RUN"
    assert_equal "$(snapshot)" "$before"
    CONFIRM=n install postgres
    refute_output_contains "RUN"
}

@test "install: not on the list: it is added for this server after the install" {
    two_servers
    beta_current
    install llm
    assert_success
    assert_output_contains "will be added for this server"
    refute_output_contains "ASK"
    assert_file_contains "$(registry)" "stack llm alpha"
}

@test "install: not on the list and the install fails: still not on it" {
    two_servers
    beta_current
    INSTALL_RC=1 install llm
    run grep -c "stack llm" "$(registry)"
    assert_output "0"
}

@test "install: another server has a newer list: nothing is installed" {
    two_servers
    remote 10.0.0.2 'serial 9' 'server alpha 10.0.0.1 ops /srv/lab' 'server beta 10.0.0.2 ops /srv/lab'
    beta_says 'stack postgres not-installed'
    local before; before=$(snapshot)
    install postgres
    assert_success
    assert_output_contains "newer server list"
    assert_output_contains "Nothing was installed."
    refute_output_contains "RUN"
    assert_equal "$(snapshot)" "$before"
}

@test "install: a per-server stack never touches the list" {
    two_servers
    local before; before=$(snapshot)
    install monitoring-agent
    assert_success
    assert_output_contains "RUN"
    assert_equal "$(snapshot)" "$before"
    refute_called "ssh"
}

@test "install: single-server mode never asks the servers" {
    write_conf 'DEPLOYMENT_MODE="single"'
    install postgres
    assert_success
    assert_output_contains "RUN"
    refute_called "ssh"
}

@test "install: a list update that fails after the install says how to fix it" {
    two_servers
    beta_current
    local defs
    defs=$(fns ai-engineering-lab.sh default_int_trap run_guarded place_stack_here)
    run lib "$defs"'
load_config
save_placements() { return 1; }
place_stack_here llm'
    assert_success
    assert_output_contains "is installed, but the server list wasn't updated"
    assert_output_contains "./scripts/servers.sh fix"
}

@test "install: a saved list with Ctrl+C is reported as updated" {
    two_servers
    beta_current
    local defs
    defs=$(fns ai-engineering-lab.sh default_int_trap run_guarded place_stack_here)
    run lib "$defs"'
load_config
save_placements() { printf "%s\n" "stack llm alpha" >> "$AI_ENGINEERING_LAB_SERVERS"; return 130; }
place_stack_here llm'
    assert_success
    assert_output_contains "The server list now has"
    refute_output_contains "wasn't updated"
}

# ── The menu: remove ──────────────────────────────────────────
# remove_stack_menu on a server where only PostgreSQL is installed. $HOW is the
# removal pick (0 keep data, 1 delete everything), $DESTROY_RC what removing returns.

remove() {
    local defs
    defs=$(fns ai-engineering-lab.sh states_or_explain default_int_trap run_guarded remove_stack_menu)
    run lib "$defs"'
STATES_KNOWN=true
DESTRUCTIVE_TAG="(!)"
PICK=-1
stack_installed() { [ "$1" = postgres ]; }
pick() { if [ "$1" = "Remove which stack?" ]; then PICK=0; else PICK=$HOW; fi; }
ui_confirm() { return 0; }
# The menu runs removals on the lab own Docker (lab-socket.bats covers that);
# here the removal steps are stubs.
on_lab_docker() { "$@"; }
run_step() { "$@" && STEP_RC=0 || STEP_RC=$?; }
remove_stack_keep_data() { echo "kept data of $1"; }
destroy_stack() { echo "destroyed $1"; return "${DESTROY_RC:-0}"; }
load_config
remove_stack_menu'
}

@test "remove: delete everything takes a stack placed here off the list" {
    two_servers
    beta_current
    sed -i 's/stack postgres beta/stack postgres alpha/' "$(registry)"
    cp "$(registry)" "$REMOTES/10.0.0.2/servers"
    HOW=1 remove
    assert_success
    assert_output_contains "destroyed postgres"
    run grep -c "stack postgres" "$(registry)"
    assert_output "0"
}

@test "remove: delete everything leaves a stack the list places on another server" {
    two_servers
    beta_current
    local before; before=$(snapshot)
    HOW=1 remove
    assert_success
    assert_equal "$(snapshot)" "$before"
}

@test "remove: keep data leaves the entry, since the data is still here" {
    two_servers
    beta_current
    sed -i 's/stack postgres beta/stack postgres alpha/' "$(registry)"
    local before; before=$(snapshot)
    HOW=0 remove
    assert_success
    assert_output_contains "kept data of postgres"
    assert_equal "$(snapshot)" "$before"
}

@test "remove: a removal that wasn't completed leaves the entry" {
    two_servers
    beta_current
    sed -i 's/stack postgres beta/stack postgres alpha/' "$(registry)"
    local before; before=$(snapshot)
    HOW=1 DESTROY_RC=2 remove
    assert_success
    assert_equal "$(snapshot)" "$before"
}

@test "remove: a failed list update warns and doesn't fail the removal" {
    two_servers
    remote 10.0.0.2 'serial 9' 'server alpha 10.0.0.1 ops /srv/lab' 'server beta 10.0.0.2 ops /srv/lab'
    sed -i 's/stack postgres beta/stack postgres alpha/' "$(registry)"
    HOW=1 remove
    assert_success
    assert_output_contains "destroyed postgres"
    assert_output_contains "Removed, but the server list still has postgres on alpha"
    assert_output_contains "setup-servers.sh"
    assert_file_contains "$(registry)" "stack postgres alpha"
}

# ── destroy.sh ────────────────────────────────────────────────

# Docker with the stacks installed, and the list placing PostgreSQL and the LLM
# gateway on alpha (this server) and the notebook stack on beta.
destroy_setup() {
    rootless_docker_host
    two_servers
    printf '%s\n' 'serial 4' \
        'server alpha 10.0.0.1 ops /srv/lab' \
        'server beta 10.0.0.2 ops /srv/lab' \
        'stack postgres alpha' 'stack llm alpha' 'stack jupyter beta' > "$(registry)"
    beta_current
}

@test "destroy.sh: one destroyed stack placed here comes off the list" {
    destroy_setup
    run bash "$REPO_ROOT/scripts/destroy.sh" <<< $'1\ny'
    assert_success
    assert_output_contains "Destroy complete"
    run grep -c "stack postgres" "$(registry)"
    assert_output "0"
    assert_file_contains "$(registry)" "stack llm alpha"
    assert_file_contains "$(registry)" "stack jupyter beta"
}

@test "destroy.sh: destroying all takes this server's stacks off the list in one write" {
    destroy_setup
    local all
    all=$(($(lib 'echo ${#STACK_ORDER[@]}') + 1))
    run bash "$REPO_ROOT/scripts/destroy.sh" <<< "$all"$'\ny\nYES'
    assert_success
    assert_equal "$(serial)" 5
    run grep -c "stack postgres\|stack llm" "$(registry)"
    assert_output "0"
    assert_file_contains "$(registry)" "stack jupyter beta"
}

@test "destroy.sh: a stack the list places elsewhere leaves the list alone" {
    destroy_setup
    sed -i 's/stack postgres alpha/stack postgres beta/' "$(registry)"
    local before; before=$(cat "$(registry)")
    run bash "$REPO_ROOT/scripts/destroy.sh" <<< $'1\ny'
    assert_success
    assert_equal "$(cat "$(registry)")" "$before"
}

@test "destroy.sh: a stack that isn't fully destroyed stays on the list, and the exit code stays" {
    destroy_setup
    fake_runtime docker "" 'case "$*" in "volume rm ailab-postgres-data") exit 1 ;; esac'
    run bash "$REPO_ROOT/scripts/destroy.sh" <<< $'1\ny'
    assert_failure 1
    assert_file_contains "$(registry)" "stack postgres alpha"
}

@test "destroy.sh: a failed list update still ends in success" {
    destroy_setup
    remote 10.0.0.2 'serial 9' 'server alpha 10.0.0.1 ops /srv/lab' 'server beta 10.0.0.2 ops /srv/lab'
    run bash "$REPO_ROOT/scripts/destroy.sh" <<< $'1\ny'
    assert_success
    assert_output_contains "Destroy complete"
    assert_output_contains "Removed, but the server list still has postgres on alpha"
}

# ── servers.sh fix ────────────────────────────────────────────

# alpha_runs <unit>... — a Docker server whose containers are exactly these services, running.
alpha_runs() {
    rootless_docker_host
    printf '%s\n' "${@%.service}" > "$HOME/units"
    fake_runtime docker "" 'case "$1 $2" in
    "container inspect") grep -qx -- "${@: -1}" "$HOME/units" && echo running ;;
    "ps -a") while read -r c; do printf "%s\trunning\n" "$c"; done < "$HOME/units" ;;
esac'
}
POSTGRES_UNITS=(ailab-postgres.service ailab-pgadmin.service)

@test "servers.sh fix --yes: puts a stack on the server that runs it, in one write" {
    two_servers
    beta_current
    beta_says 'stack postgres not-installed'
    alpha_runs "${POSTGRES_UNITS[@]}"
    run servers fix --yes
    assert_success
    assert_output_contains "PostgreSQL + pgAdmin runs on alpha, but the server list has it on beta"
    assert_file_contains "$(registry)" "stack postgres alpha"
    assert_equal "$(serial)" 5
    assert_called "ops@10.0.0.2 cd /srv/lab && ./scripts/sync-servers.sh --receive beta"
}

@test "servers.sh fix: without a terminal and without --yes it only lists" {
    two_servers
    beta_current
    beta_says 'stack postgres not-installed'
    alpha_runs "${POSTGRES_UNITS[@]}"
    local before; before=$(snapshot)
    run servers fix
    assert_failure 1
    assert_output_contains "runs on alpha, but the server list has it on beta"
    assert_equal "$(snapshot)" "$before"
}

@test "servers.sh fix: nothing wrong exits 0 and changes nothing" {
    two_servers
    beta_current
    beta_says 'stack postgres running'
    alpha_runs
    local before; before=$(snapshot)
    run servers fix --yes
    assert_success
    assert_output_contains "matches what the servers run"
    assert_equal "$(snapshot)" "$before"
}

@test "servers.sh fix --yes: a stack running on both servers is explained, never changed" {
    two_servers
    beta_current
    beta_says 'stack postgres running'
    alpha_runs "${POSTGRES_UNITS[@]}"
    local before; before=$(snapshot)
    run servers fix --yes
    assert_failure 1
    assert_output_contains "besides beta"
    assert_equal "$(snapshot)" "$before"
}

@test "servers.sh fix --yes: a server that doesn't answer can't be checked, nothing changes" {
    two_servers
    beta_current
    alpha_runs "${POSTGRES_UNITS[@]}"
    local before; before=$(snapshot)
    run servers fix --yes
    assert_failure 1
    assert_output_contains "couldn't be checked"
    assert_equal "$(snapshot)" "$before"
}

@test "servers.sh fix --yes: refused while another server has a newer list" {
    two_servers
    remote 10.0.0.2 'serial 9' 'server alpha 10.0.0.1 ops /srv/lab' 'server beta 10.0.0.2 ops /srv/lab'
    beta_says 'stack postgres not-installed'
    alpha_runs "${POSTGRES_UNITS[@]}"
    local before; before=$(snapshot)
    run servers fix --yes
    assert_failure 1
    assert_output_contains "newer server list"
    assert_equal "$(snapshot)" "$before"
}

@test "servers.sh fix: needs a multi-server setup" {
    write_conf 'DEPLOYMENT_MODE="single"'
    run servers fix --yes
    assert_failure 1
    assert_output_contains "isn't set up for multi-server"
}

@test "servers.sh status: suggests servers.sh fix when the list can be corrected" {
    two_servers
    beta_current
    beta_says 'stack postgres not-installed'
    alpha_runs "${POSTGRES_UNITS[@]}"
    run servers status
    assert_output_contains "./scripts/servers.sh fix"
}

# ── The menu's server list ────────────────────────────────────

@test "menu: a stack running where the list doesn't have it is shown, and the entry offered" {
    three_servers
    local defs
    defs=$(fns ai-engineering-lab.sh local_stack_state show_placement_mismatches menu_entry_shown)
    run lib "$defs"'
load_config
declare -A SVC_STATE=()
STATES_KNOWN=true
hdr_more() { echo "$1"; }
PEER_ANSWERED[beta]=1; PEER_ANSWERED[gamma]=1
PEER_STATE[beta:llm]=running; PEER_STATE[gamma:llm]=not-installed
PEER_STATE[beta:postgres]=running; PEER_STATE[gamma:jupyter]=running
PEER_STATE[beta:jupyter]=running
show_placement_mismatches
echo "fixable $MISMATCH_FIXABLE"
menu_entry_shown fix_servers && echo shown'
    assert_success
    assert_output_contains "LLM gateway (Ollama + LiteLLM) runs on beta, but the server list doesn't have it"
    assert_output_contains "Jupyter"
    assert_output_contains "runs on beta, gamma: a stack belongs on one server"
    assert_output_contains "fixable 1"
    assert_output_contains "shown"
}

@test "menu: with nothing to correct the entry is hidden" {
    two_servers
    local defs
    defs=$(fns ai-engineering-lab.sh local_stack_state show_placement_mismatches menu_entry_shown)
    run lib "$defs"'
load_config
declare -A SVC_STATE=()
STATES_KNOWN=true
hdr_more() { echo "$1"; }
PEER_ANSWERED[beta]=1
PEER_STATE[beta:postgres]=running
show_placement_mismatches
menu_entry_shown fix_servers || echo hidden'
    assert_success
    assert_output "hidden"
}
