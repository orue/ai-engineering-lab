#!/usr/bin/env bats
# shellcheck disable=SC2016,SC2030,SC2031  # lib snippets expand in the library shell; bats subshells
# SSH keys between servers: ensure_ssh_access, authorize_keys and link_server.
# ssh is a stub: key login works once $STATE/out (to the other server) or
# $STATE/back (from it to here) exists.

load ../helpers

setup() {
    sandbox_setup
    export STATE="$BATS_TEST_TMPDIR/state" AI_ENGINEERING_LAB_SCAN_ROOT="$BATS_TEST_TMPDIR/root"
    mkdir -p "$STATE" "$AI_ENGINEERING_LAB_SCAN_ROOT/etc/ssh" "$HOME/.ssh"
    echo 'ssh-ed25519 HOSTKEY root@alpha' > "$AI_ENGINEERING_LAB_SCAN_ROOT/etc/ssh/ssh_host_ed25519_key.pub"
    echo 'ssh-ed25519 MINE ops@alpha' > "$HOME/.ssh/id_ed25519.pub"
    stub ssh 'case "${*: -1}" in
    *"ops@10.0.0.1 true") [ -f "$STATE/back" ] ;;
    true) [ -f "$STATE/out" ] || { echo "${REFUSAL:-Permission denied (publickey,password).}" >&2; exit 255; } ;;
    *"cat \"\$HOME\"/.ssh/id_*.pub") echo "ssh-ed25519 THEIRS ops@beta" ;;
    *known_hosts*) cat > "$STATE/known_hosts"; touch "$STATE/back" ;;
esac'
    stub ssh-copy-id 'touch "$STATE/out"'
    write_conf 'THIS_SERVER="alpha"' 'DEPLOYMENT_MODE="multi"'
    mkdir -p "$HOME/.config/ai-engineering-lab"
    printf '%s\n' 'serial 1' 'server alpha 10.0.0.1 ops /srv/lab' \
        'server beta 10.0.0.2 ops /srv/lab' > "$HOME/.config/ai-engineering-lab/servers"
}

# The library with a terminal and "yes" to every question.
linked() { lib "ssh_can_prompt() { true; }; ui_confirm() { true; }; load_config; $1"; }

@test "ensure_ssh_access: a refused key is copied over" {
    run linked 'ensure_ssh_access ops 10.0.0.2'
    assert_success
    assert_called "ssh-copy-id ops@10.0.0.2"
}

@test "ensure_ssh_access: without a terminal it says what to run" {
    run lib 'ssh_can_prompt() { false; }; ensure_ssh_access ops 10.0.0.2'
    [ "$status" -eq 1 ]
    assert_output_contains "ssh-copy-id ops@10.0.0.2"
}

@test "ensure_ssh_access: no answer is left to the caller" {
    REFUSAL="ssh: connect to host 10.0.0.2 port 22: Connection timed out" run linked 'ensure_ssh_access ops 10.0.0.2'
    [ "$status" -eq 2 ]
    [ -z "$output" ]
}

@test "link_server: sets up both directions" {
    run linked 'link_server beta'
    assert_success
    grep -qx 'ssh-ed25519 THEIRS ops@beta' "$HOME/.ssh/authorized_keys"
    grep -qx '10.0.0.1 ssh-ed25519 HOSTKEY' "$STATE/known_hosts"
}

@test "link_server: declining leaves authorized_keys alone" {
    touch "$STATE/out"
    run lib 'ssh_can_prompt() { true; }; ui_confirm() { false; }; load_config; link_server beta'
    [ "$status" -eq 1 ]
    [ ! -e "$HOME/.ssh/authorized_keys" ]
}

@test "authorize_keys: options and junk are refused, a key is added once" {
    printf 'ssh-rsa OLD a@b' > "$HOME/.ssh/authorized_keys"
    run lib 'printf "%s\n" "command=\"x\" ssh-rsa EVIL" "junk" "ssh-ed25519 NEW c@d" "ssh-ed25519 NEW c@d" | authorize_keys'
    assert_success
    [ "$(cat "$HOME/.ssh/authorized_keys")" = $'ssh-rsa OLD a@b\nssh-ed25519 NEW c@d' ]
}
