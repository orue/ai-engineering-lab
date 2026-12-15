#!/usr/bin/env bats
# backup.sh and restore.sh, run whole. The fake runtime keeps each volume as a
# directory and really runs the helper container's command on it, so these
# tests check what ends up in an archive and in a volume.
#
# Single-quoted code runs later, in a stub (SC2016). Each test sets its own
# variables in its own subshell (SC2030, SC2031), $PICKS is split on purpose
# (SC2086) and the names ls lists are fixed ones (SC2012).
# shellcheck disable=SC2016,SC2030,SC2031,SC2086,SC2012

load ../helpers

setup() {
    sandbox_setup
    export BACKUP_DEST="$BATS_TEST_TMPDIR/drive"
    export TIMESTAMP=20261127-120000
    # These tests are about volumes; backup-settings.bats covers the rest.
    export BACKUP_STATE=no BACKUP_PG_DUMP=no
    mkdir -p "$BACKUP_DEST"
}

# ── Fixtures ──────────────────────────────────────────────────

VOLUMES=(ailab-cloudbeaver-data ailab-dashboard-app ailab-garage-data ailab-garage-meta
    ailab-jupyter-work ailab-ollama-data ailab-postgres-data)
SERVICES=(ailab-postgres ailab-cloudbeaver ailab-dashboard ailab-garage ailab-ollama
    ailab-litellm ailab-jupyter)

vol() { echo "$BATS_TEST_TMPDIR/volumes/$1"; }
backups() { echo "$BACKUP_DEST/ai-engineering-lab"; }
running() { echo "$BATS_TEST_TMPDIR/running/$1"; }
installed() { echo "$BATS_TEST_TMPDIR/installed/$1"; }

# The helper container: map /data and /backup to the mounted directories and run
# its command. It refuses to touch anything outside the test's directory (output
# may also go to /dev/null). A run that only reads the backup mounts no /data.
helper_run() {
    cat << 'EOF'
shift
data="" backup=""
while [ $# -gt 0 ]; do
    case "$1" in
        -v) spec=$2; src=${spec%%:*}; dst=${spec#*:}; dst=${dst%%:*}
            [[ "$src" == /* ]] || src="$t/volumes/$src"
            case "$dst" in /data) data=$src ;; /backup) backup=$src ;; esac
            shift 2 ;;
        sh) cmd=$3; break ;;
        *) shift ;;
    esac
done
[[ "$backup" == "$t"/* ]] && [[ -z "$data" || "$data" == "$t"/* ]] \
    || { echo "fake runtime: unsafe mount" >&2; exit 99; }
[[ -n "$data" || "$cmd" != */data* ]] || { echo "fake runtime: /data isn't mounted" >&2; exit 99; }
cmd=${cmd//\/data/@D@}; cmd=${cmd//\/backup/@B@}
cmd=${cmd//@D@/$data}; cmd=${cmd//@B@/$backup}
set -f
for word in $cmd; do
    word=${word//\'/}; word=${word##*>}
    [[ "$word" != /* || "$word" == "$t"/* || "$word" == /dev/null ]] \
        || { echo "fake runtime: unsafe path $word" >&2; exit 99; }
done
[ -d "$backup" ] && [[ -z "$data" || -d "$data" ]] || exit 125
cd "$t" && sh -c "$cmd"
EOF
}

# volume_runtime podman|docker
volume_runtime() {
    mkdir -p "$BATS_TEST_TMPDIR"/{volumes,running,installed,using}
    fake_runtime "$1" "" "t='$BATS_TEST_TMPDIR'"'
case "$1 ${2:-}" in
    "volume inspect") [ -d "$t/volumes/$3" ]; exit ;;
    "volume create") mkdir -p "$t/volumes/$3"; exit ;;
    "ps -a") cat "$t/using/${4#volume=}" 2>/dev/null; exit 0 ;;
    "container inspect")
        name=${5}
        [ -e "$t/installed/$name" ] || exit 1
        if [ -e "$t/running/$name" ]; then echo running; else echo exited; fi; exit ;;
    "stop "*) rm -f "$t/running/$2"; exit ;;
    "start "*) touch "$t/running/$2"; exit ;;
esac
[ "$1" = run ] || exit 0
'"$(helper_run)"
}

# server podman|docker — that runtime, with every service installed and running
# and every volume holding data. Docker is rootless: the scripts check the
# daemon's socket, and the rootful one's path can't be faked.
server() {
    if [ "$1" = docker ]; then
        use_runtime docker rootless
        export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/xdg"
        [ -S "$XDG_RUNTIME_DIR/docker.sock" ] || fake_socket "$XDG_RUNTIME_DIR/docker.sock"
    else
        use_runtime "$1"
    fi
    volume_runtime "$1"
    stub systemctl "t='$BATS_TEST_TMPDIR'"'
unit=${3:-}; unit=${unit%.service}
case "${2:-}" in
    is-active) [ -e "$t/running/$unit" ] ;;
    is-enabled) [ -e "$t/installed/$unit" ] ;;
    stop) rm -f "$t/running/$unit" ;;
    start) touch "$t/running/$unit" ;;
esac'
    local name
    for name in "${SERVICES[@]}"; do
        touch "$(installed "$name")" "$(running "$name")"
    done
    for name in "${VOLUMES[@]}"; do fill "$name"; done
}

# fill <volume> [label] — files, a dotfile and a subdirectory.
fill() {
    mkdir -p "$(vol "$1")/sub dir"
    echo "$1 ${2:-original}" > "$(vol "$1")/file"
    echo "hidden ${2:-original}" > "$(vol "$1")/.hidden"
    echo "nested ${2:-original}" > "$(vol "$1")/sub dir/nested"
}

# Every file in the volumes, with checksums.
data() { (cd "$BATS_TEST_TMPDIR/volumes" && find . -type f -exec md5sum {} + | sort -k2); }
# Change every volume: edit, delete and add a file.
damage() {
    local name
    for name in "${VOLUMES[@]}"; do
        echo changed > "$(vol "$name")/file"
        rm -f "$(vol "$name")/.hidden"
        echo new > "$(vol "$name")/added"
    done
}

backup() { run_script backup.sh "$@"; }
restore() { run_script restore.sh "$@"; }
# restore_asking <input> [args...] — restore.sh with that on stdin.
restore_asking() { bash "$REPO_ROOT/scripts/restore.sh" "${@:2}" <<< "$1"; }

# old_backups <name>... — earlier backup folders with an archive in each.
old_backups() {
    local name
    for name in "$@"; do
        mkdir -p "$(backups)/$name"
        echo old > "$(backups)/$name/ailab-postgres-data.tar.gz"
    done
}

# tar that fails when unpacking, so an archive passes the check and then fails
# to restore. With a volume name, only that volume's archive fails.
failing_extraction() {
    stub tar "case \"\$1 \${2:-}\" in x*' '*${1:-}*.tar.gz) exit 2 ;; esac
exec '$BATS_RUN_TMPDIR/safe-bin/tar' \"\$@\""
}

# folder_backup <dir> <volume>... — a backup in the older format: a plain folder
# per volume.
folder_backup() {
    local dir="$1" name
    mkdir -p "$dir"
    for name in "${@:2}"; do cp -a "$(vol "$name")" "$dir/"; done
}

# wrap <command> <body> — run the body before an existing stub, which still
# handles the call unless the body exits.
wrap() {
    mv "$STUB_BIN/$1" "$STUB_BIN/wrapped-$1"
    stub "$1" "$2
exec '$STUB_BIN/wrapped-$1' \"\$@\""
}

# gum's menus pick the Nth entry for each N in $PICKS (0 or none cancels), and
# confirmations take the answers given here.
fake_gum() {
    printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/answers"
    printf '%s\n' ${PICKS:-0} > "$BATS_TEST_TMPDIR/picks"
    stub gum "t='$BATS_TEST_TMPDIR'"'
case "$1" in
    style) printf "%s\n" "${@: -1}" ;;
    filter|choose)
        n=$(head -n 1 "$t/picks"); sed -i 1d "$t/picks"
        list=$(cat); printf "%s\n" "$list" >> "$t/offered"
        [ "${n:-0}" -gt 0 ] && sed -n "${n}p" <<< "$list" ;;
    confirm) a=$(head -n 1 "$t/answers"); sed -i 1d "$t/answers"; [ "$a" = y ] ;;
esac'
    unset AI_ENGINEERING_LAB_NO_GUM
}

# ── Where backups go ──────────────────────────────────────────

@test "backup: the destination defaults to /mnt/backup and must exist" {
    [ ! -e /mnt/backup ] || skip "this machine has /mnt/backup"
    server podman
    unset BACKUP_DEST
    run backup --all
    assert_failure 1
    assert_output_contains "Backup destination /mnt/backup does not exist."
    refute_called "podman run"
}

@test "backup: BACKUP_DEST is read from .env, ~ meaning home" {
    server podman
    unset BACKUP_DEST
    mkdir "$HOME/saved"
    write_env 'BACKUP_DEST="~/saved"'
    run backup --all
    assert_success
    [ -f "$HOME/saved/ai-engineering-lab/$TIMESTAMP/ailab-postgres-data.tar.gz" ]
}

@test "backup: BACKUP_DEST in the environment beats .env" {
    server podman
    write_env "BACKUP_DEST=$BATS_TEST_TMPDIR/elsewhere"
    mkdir "$BATS_TEST_TMPDIR/elsewhere"
    run backup --all
    assert_success
    [ -d "$(backups)/$TIMESTAMP" ]
    assert_equal "$(ls -A "$BATS_TEST_TMPDIR/elsewhere")" ""
}

@test "backup: a missing destination is an error and isn't created" {
    server podman
    export BACKUP_DEST="$BATS_TEST_TMPDIR/unplugged"
    run backup --all
    assert_failure 1
    assert_output_contains "$BACKUP_DEST does not exist"
    [ ! -e "$BACKUP_DEST" ]
    refute_called "podman run"
}

@test "backup: before setup there is nothing to back up" {
    run backup --all
    assert_success
    assert_output_contains "nothing to back up"
    assert_equal "$(ls -A "$BACKUP_DEST")" ""
}

@test "backup: a recorded runtime that isn't installed is an error" {
    server podman
    unstub podman
    run backup --all
    assert_failure 1
    assert_output_contains "isn't installed"
    assert_equal "$(ls -A "$BACKUP_DEST")" ""
}

# ── What gets backed up ───────────────────────────────────────

@test "backup: --all archives every volume's files" {
    local rt name extracted
    for rt in podman docker; do
        rm -rf "$(backups)"
        server "$rt"
        run backup --all
        assert_success
        assert_output_contains "Backup complete"
        assert_output_contains "Location: $(backups)/$TIMESTAMP"
        assert_equal "$(ls "$(backups)/$TIMESTAMP")" "$(printf '%s.tar.gz\n' "${VOLUMES[@]}")"
        for name in "${VOLUMES[@]}"; do
            extracted="$BATS_TEST_TMPDIR/extracted/$rt/$name"
            mkdir -p "$extracted"
            tar xzf "$(backups)/$TIMESTAMP/$name.tar.gz" -C "$extracted"
            diff -r "$extracted" "$(vol "$name")"
        done
    done
}

@test "backup: volumes are mounted read-only and nothing is changed" {
    local before
    server podman
    before=$(data)
    run backup --all
    assert_success
    assert_equal "$(data)" "$before"
    assert_equal "$(grep -c '^podman run .*:/data:ro ' "$STUB_LOG")" 7
    refute_called "volume rm"
    refute_called "volume create"
}

@test "backup: a missing volume is skipped with a warning" {
    server podman
    rm -rf "$(vol ailab-garage-data)"
    run backup --all
    assert_success
    assert_output_contains "Skipping ailab-garage-data (volume not found)"
    [ ! -e "$(backups)/$TIMESTAMP/ailab-garage-data.tar.gz" ]
    [ -f "$(backups)/$TIMESTAMP/ailab-garage-meta.tar.gz" ]
}

@test "backup: one stack picked from the menu gets only its volumes" {
    server podman
    PICKS=2 fake_gum
    run backup
    assert_success
    assert_equal "$(ls "$(backups)/$TIMESTAMP")" "ailab-cloudbeaver-data.tar.gz
ailab-postgres-data.tar.gz"
}

@test "backup: cancelling the menu does nothing" {
    server podman
    old_backups 20260101-000000
    export MAX_BACKUPS=0
    fake_gum
    run backup
    assert_success
    assert_output_contains "Cancelled."
    assert_equal "$(ls "$(backups)")" 20260101-000000
    refute_called "podman run"
}

@test "backup: only rootful Docker hands the archive back to the user" {
    local mine
    mine="chown $(id -u):$(id -g)"
    # Rootful Docker's socket can't be faked, so run a copy of the script whose
    # library takes the daemon to be up.
    mkdir "$BATS_TEST_TMPDIR/scripts"
    cp "$REPO_ROOT"/scripts/{backup.sh,lib-ai-engineering-lab.sh,lib-server-profile.sh,lib-recommend.sh,lib-access.sh,lib-placement.sh,lib-s3.sh} "$BATS_TEST_TMPDIR/scripts/"
    echo 'runtime_status() { echo ok; }' >> "$BATS_TEST_TMPDIR/scripts/lib-ai-engineering-lab.sh"
    use_runtime docker rootful
    volume_runtime docker
    fill ailab-postgres-data
    stub chown
    run bash "$BATS_TEST_TMPDIR/scripts/backup.sh" --all
    assert_success
    assert_called "$mine '/backup/ailab-postgres-data.tar.gz'"
    # Run before the folder gets its final name.
    assert_called "chown $(id -u):$(id -g) $(backups)/.partial-$TIMESTAMP."

    : > "$STUB_LOG"
    rm -f "$(conf_file)"
    server podman
    run backup --all
    assert_success
    refute_called "chown"

    : > "$STUB_LOG"
    rm -f "$(conf_file)"
    server docker
    run backup --all
    assert_success
    refute_called "chown"
}

@test "backup: a failed archive ends in error and removes no old backup" {
    server podman
    old_backups 20260101-000000 20260102-000000
    export MAX_BACKUPS=1
    rm -rf "$(vol ailab-postgres-data)"
    mkdir "$(vol ailab-postgres-data)"
    stub tar 'exit 2'
    run backup --all
    assert_failure
    refute_output_contains "Backup complete"
    [ -d "$(backups)/20260101-000000" ]
    [ -d "$(backups)/20260102-000000" ]
}

# ── Retention ─────────────────────────────────────────────────

@test "backup: the newest MAX_BACKUPS are kept, the oldest removed" {
    server podman
    old_backups 20260301-000000 20250101-000000 20261101-000000 20260101-000000
    export MAX_BACKUPS=3
    run backup --all
    assert_success
    assert_equal "$(ls "$(backups)")" "20260301-000000
20261101-000000
$TIMESTAMP"
    assert_output_contains "Removing old backup: 20250101-000000"
    assert_output_contains "Removing old backup: 20260101-000000"
}

@test "backup: seven are kept by default" {
    server podman
    old_backups 2026010{1,2,3,4,5,6,7}-000000
    run backup --all
    assert_success
    assert_equal "$(ls "$(backups)" | wc -l)" 7
    [ ! -e "$(backups)/20260101-000000" ]
    [ -d "$(backups)/20260102-000000" ]
}

@test "backup: nothing is removed at or under the limit" {
    server podman
    old_backups 20260101-000000 20260102-000000
    export MAX_BACKUPS=3
    run backup --all
    assert_success
    assert_output_contains "No old backups to remove (3/3)."
    assert_equal "$(ls "$(backups)" | wc -l)" 3
}

@test "backup: files and anything outside the backup folder are left alone" {
    server podman
    old_backups 20260101-000000 20260102-000000
    mkdir "$BACKUP_DEST/photos"
    touch "$BACKUP_DEST/photos/one" "$(backups)/00-notes.txt"
    export MAX_BACKUPS=1
    run backup --all
    assert_success
    assert_equal "$(ls "$(backups)")" "00-notes.txt
$TIMESTAMP"
    [ -f "$BACKUP_DEST/photos/one" ]
}

# ── restore.sh: choosing a backup ─────────────────────────────

@test "restore: --help and unknown options change nothing" {
    server podman
    run restore --help
    assert_success
    assert_output_contains "--from"
    run restore --al
    assert_failure 1
    assert_output_contains "Unknown option: --al"
    refute_called "podman run"
}

@test "restore: before setup there is nothing to restore into" {
    run restore --all --yes
    assert_success
    assert_output_contains "nothing to restore into"
}

@test "restore: a missing backup folder is an error" {
    server podman
    run restore --all --yes
    assert_failure 1
    assert_output_contains "Backup directory $(backups) does not exist."
    run restore --from "$BATS_TEST_TMPDIR/nope" --all --yes
    assert_failure 1
    assert_output_contains "Backup $BATS_TEST_TMPDIR/nope does not exist."
    run restore --all --yes --from
    assert_failure
    refute_called "podman run"
    refute_called "stop"
}

@test "restore: an empty backup folder is an error" {
    server podman
    mkdir "$(backups)"
    run restore --all --yes
    assert_failure 1
    assert_output_contains "No backups found"
    refute_called "podman run"
}

@test "restore: the picker lists backups newest first and uses the chosen one" {
    server podman
    TIMESTAMP=20260101-000000 backup --all
    local name
    for name in "${VOLUMES[@]}"; do fill "$name" later; done
    TIMESTAMP=20260601-000000 backup --all
    damage
    PICKS="2 1" fake_gum y
    run restore
    assert_success
    assert_equal "$(grep -o '^2026[0-9-]*' "$BATS_TEST_TMPDIR/offered")" "20260601-000000
20260101-000000"
    assert_equal "$(cat "$(vol ailab-garage-data)/file")" "ailab-garage-data original"
}

@test "restore: cancelling either menu changes nothing" {
    local picks before
    server podman
    backup --all
    damage
    before=$(data)
    for picks in 0 "1 0"; do
        PICKS="$picks" fake_gum y
        run restore
        assert_success
        assert_output_contains "Cancelled."
    done
    assert_equal "$(data)" "$before"
    refute_called "stop"
}

# ── restore.sh: confirmation ──────────────────────────────────

@test "restore: --all needs a yes before anything is touched" {
    local input before
    server podman
    backup --all
    damage
    before=$(data)
    : > "$STUB_LOG"
    for input in n "" maybe; do
        run restore_asking "$input" --from "$(backups)/$TIMESTAMP" --all
        assert_success
        assert_output_contains "Cancelled."
    done
    run restore --from "$(backups)/$TIMESTAMP" --all
    assert_output_contains "Cancelled."
    assert_equal "$(data)" "$before"
    refute_called "podman run"
    refute_called "podman rm"
    refute_called "systemctl --user stop"
}

@test "restore: a yes restores everything" {
    server podman
    local original
    original=$(data)
    backup --all
    damage
    run restore_asking y --from "$(backups)/$TIMESTAMP" --all
    assert_success
    assert_equal "$(data)" "$original"
}

@test "restore: declining one stack changes nothing" {
    server podman
    backup --all
    damage
    local before
    before=$(data)
    PICKS="1 2" fake_gum n
    run restore
    assert_success
    assert_called "gum confirm This will overwrite PostgreSQL + CloudBeaver volume data."
    assert_equal "$(data)" "$before"
    refute_called "systemctl --user stop"
}

@test "restore: one stack restores only its volumes and services" {
    server podman
    backup --all
    damage
    local others
    others=$(data | grep -vE 'ailab-postgres-data|ailab-cloudbeaver-data')
    : > "$STUB_LOG"
    PICKS="1 2" fake_gum y
    run restore
    assert_success
    assert_equal "$(cat "$(vol ailab-postgres-data)/file")" "ailab-postgres-data original"
    assert_equal "$(data | grep -vE 'ailab-postgres-data|ailab-cloudbeaver-data')" "$others"
    refute_called "garage"
}

# ── restore.sh: the data ──────────────────────────────────────

@test "restore: volumes end up exactly as backed up, on either runtime" {
    local rt original
    for rt in podman docker; do
        rm -rf "$(backups)" "$BATS_TEST_TMPDIR/volumes" "$(conf_file)"
        server "$rt"
        original=$(data)
        backup --all
        damage
        run restore --from "$(backups)/$TIMESTAMP" --all --yes
        assert_success
        assert_output_contains "Restore complete"
        assert_equal "$rt: $(data)" "$rt: $original"
    done
}

@test "restore: a Podman backup restores into Docker" {
    server podman
    local original
    original=$(data)
    backup --all
    damage
    rm -f "$(conf_file)"
    server docker
    damage
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_success
    assert_equal "$(data)" "$original"
}

@test "restore: a missing volume is created first" {
    server podman
    local original
    original=$(data)
    backup --all
    rm -rf "$(vol ailab-garage-data)"
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_success
    assert_called "podman volume create ailab-garage-data"
    assert_equal "$(data)" "$original"
}

@test "restore: an older backup of plain folders still restores" {
    server podman
    local old="$BATS_TEST_TMPDIR/rsync-backup"
    mkdir -p "$old"
    cp -a "$(vol ailab-postgres-data)" "$old/"
    damage
    run restore --from "$old" --all --yes
    assert_success
    diff -r "$old/ailab-postgres-data" "$(vol ailab-postgres-data)"
    # The backup itself is only read.
    assert_called "-v $old/ailab-postgres-data:/backup:ro"
}

@test "restore: volumes the backup doesn't hold are left alone" {
    server podman
    backup --all
    rm "$(backups)/$TIMESTAMP"/{ailab-cloudbeaver-data,ailab-garage-data,ailab-garage-meta}.tar.gz
    damage
    local untouched
    untouched=$(data | grep -E 'ailab-cloudbeaver-data|ailab-garage-data|ailab-garage-meta')
    : > "$STUB_LOG"
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_success
    assert_equal "$(data | grep -E 'ailab-cloudbeaver-data|ailab-garage-data|ailab-garage-meta')" "$untouched"
    assert_output_contains "Skipping ailab-cloudbeaver-data (not in this backup)"
    assert_output_contains "No volumes for Object storage (Garage) found in this backup"
    refute_called "systemctl --user stop ailab-garage.service"
}

@test "restore: archives are only read" {
    server podman
    backup --all
    local before
    before=$(md5sum "$(backups)/$TIMESTAMP"/*)
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_success
    assert_equal "$(md5sum "$(backups)/$TIMESTAMP"/*)" "$before"
    assert_equal "$(grep 'xzf' "$STUB_LOG" | grep -cv ':/backup:ro ')" 0
}

# ── restore.sh: services ──────────────────────────────────────

# The line numbers of a pattern in the call log.
lines_of() { grep -n -- "$1" "$STUB_LOG" | cut -d: -f1; }

@test "restore: Podman stops services, removes their containers, restores, restarts" {
    server podman
    backup --all
    echo ailab-postgres > "$BATS_TEST_TMPDIR/using/ailab-postgres-data"
    : > "$STUB_LOG"
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_success
    local stopped removed written started
    stopped=$(lines_of 'systemctl --user stop ailab-cloudbeaver.service')
    removed=$(lines_of 'podman rm -f ailab-postgres')
    written=$(lines_of '^podman run .*ailab-postgres-data:/data')
    started=$(lines_of 'systemctl --user start ailab-postgres.service')
    [ "$stopped" -lt "$removed" ]
    [ "$removed" -lt "$written" ]
    [ "$written" -lt "$started" ]
    local name
    for name in "${SERVICES[@]}"; do [ -e "$(running "$name")" ]; done
}

@test "restore: Docker stops containers, restores, starts them again" {
    server docker
    backup --all
    : > "$STUB_LOG"
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_success
    local stopped written started
    stopped=$(lines_of 'docker stop ailab-cloudbeaver')
    written=$(lines_of '^docker run .*ailab-postgres-data:/data')
    started=$(lines_of 'docker start ailab-postgres')
    [ "$stopped" -lt "$written" ]
    [ "$written" -lt "$started" ]
    refute_called "docker rm"
    refute_called "systemctl"
}

@test "restore: services that aren't installed aren't started" {
    server podman
    backup --all
    rm "$(installed ailab-garage)" "$(running ailab-garage)"
    : > "$STUB_LOG"
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_success
    refute_called "stop ailab-garage.service"
    refute_called "start ailab-garage.service"
    assert_called "start ailab-postgres.service"
}

@test "restore: a service that won't stop leaves its data alone" {
    server podman
    backup --all
    damage
    local before
    before=$(data)
    stub systemctl 'case "${2:-}" in stop) exit 1 ;; esac'
    : > "$STUB_LOG"
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_failure
    assert_equal "$(data)" "$before"
    refute_called ":/data "
}

# ── A run that fails, or has nothing to save ──────────────────

@test "backup: an unreachable runtime isn't reported as a complete backup" {
    local rt
    old_backups 20260101-000000
    export MAX_BACKUPS=1
    for rt in podman docker; do
        rm -f "$(conf_file)"
        server "$rt"
        fake_runtime "$rt" "" 'exit 125'
        run backup --all
        assert_failure 1
        refute_output_contains "Backup complete"
        refute_output_contains "volume not found"
        assert_equal "$(ls -A "$(backups)")" 20260101-000000
    done
}

@test "backup: a runtime that stops answering partway saves nothing" {
    server podman
    # Gone once ailab-garage-data is asked for.
    wrap podman "[ ! -e '$BATS_TEST_TMPDIR/gone' ] || exit 125
if [ \"\${3:-}\" = ailab-garage-data ]; then touch '$BATS_TEST_TMPDIR/gone'; exit 125; fi"
    old_backups 20260101-000000
    export MAX_BACKUPS=1
    run backup --all
    assert_failure 1
    refute_output_contains "Backup complete"
    assert_equal "$(ls -A "$(backups)")" 20260101-000000
}

@test "backup: an empty backup doesn't push out real ones" {
    server podman
    mv "$BATS_TEST_TMPDIR/volumes" "$BATS_TEST_TMPDIR/no-volumes"
    old_backups 20260101-000000
    export MAX_BACKUPS=1
    run backup --all
    assert_failure 1
    assert_output_contains "Nothing was backed up"
    refute_output_contains "Backup complete"
    assert_equal "$(ls -A "$(backups)")" 20260101-000000
    [ -f "$(backups)/20260101-000000/ailab-postgres-data.tar.gz" ]
}

@test "backup: a failed run leaves nothing that looks like a backup" {
    server podman
    stub tar 'touch "$2"; exit 2'
    run backup --all
    assert_failure
    assert_output_contains "Backup failed"
    assert_equal "$(ls -A "$(backups)")" ""
}

@test "backup: a run that fails after some archives removes those too" {
    server podman
    old_backups 20260101-000000
    export MAX_BACKUPS=1
    stub tar "case \"\$2\" in *ailab-garage-data*) touch \"\$2\"; exit 2 ;; esac
exec '$BATS_RUN_TMPDIR/safe-bin/tar' \"\$@\""
    run backup --all
    assert_failure
    assert_output_contains "ailab-postgres-data"
    assert_equal "$(ls -A "$(backups)")" 20260101-000000
}

@test "backup: an interrupted run leaves nothing behind" {
    server podman
    # The first archive is written, then the script is told to stop.
    wrap podman "if [ \"\$1\" = run ]; then '$STUB_BIN/wrapped-podman' \"\$@\"; kill -TERM \$PPID; exit 0; fi"
    run backup --all
    assert_failure 143
    assert_equal "$(grep -c '^wrapped-podman run\|^podman run' "$STUB_LOG")" 2
    assert_equal "$(ls -A "$(backups)")" ""
}

@test "backup: a failed run leaves an earlier backup of the same TIMESTAMP alone" {
    server podman
    backup --all
    local before
    before=$(md5sum "$(backups)/$TIMESTAMP"/*)
    fill ailab-postgres-data later
    stub tar 'touch "$2"; exit 2'
    run backup --all
    assert_failure
    assert_equal "$(md5sum "$(backups)/$TIMESTAMP"/*)" "$before"
    assert_equal "$(ls -A "$(backups)")" "$TIMESTAMP"
}

@test "backup: a reused TIMESTAMP adds to that backup" {
    server podman
    PICKS=2 fake_gum
    backup
    PICKS=3 fake_gum
    run backup
    assert_success
    assert_equal "$(ls -A "$(backups)")" "$TIMESTAMP"
    assert_equal "$(ls -A "$(backups)/$TIMESTAMP")" "ailab-cloudbeaver-data.tar.gz
ailab-garage-data.tar.gz
ailab-garage-meta.tar.gz
ailab-postgres-data.tar.gz"
}

@test "backup: a TIMESTAMP that isn't a plain folder name is refused" {
    server podman
    local name
    for name in ../escape a/b . .hidden; do
        TIMESTAMP="$name" run backup --all
        assert_failure 1
        assert_output_contains "TIMESTAMP must be a folder name"
    done
    assert_equal "$(ls -A "$BACKUP_DEST")" ""
    refute_called "podman run"
}

# ── Retention: which folders, and how many ────────────────────

@test "backup: folders that aren't backups are neither counted nor removed" {
    server podman
    old_backups 20260101-000000 0-before-upgrade .partial-20250101-000000.7
    # Not this script's, and an empty one an earlier version could leave.
    mkdir "$(backups)/0-keep-this" "$(backups)/20250101-000000"
    export MAX_BACKUPS=2
    run backup --all
    assert_success
    assert_output_contains "No old backups to remove (2/2)."
    assert_equal "$(ls -A "$(backups)")" ".partial-20250101-000000.7
0-before-upgrade
0-keep-this
20250101-000000
20260101-000000
$TIMESTAMP"
}

@test "backup: an old backup of plain folders counts and can be removed" {
    server podman
    mkdir -p "$(backups)/20250101-000000/ailab-postgres-data"
    export MAX_BACKUPS=1
    run backup --all
    assert_success
    assert_equal "$(ls "$(backups)")" "$TIMESTAMP"
}

@test "backup: a link in the backup folder isn't followed or removed" {
    server podman
    old_backups 20260101-000000
    mkdir "$BACKUP_DEST/elsewhere"
    touch "$BACKUP_DEST/elsewhere/ailab-postgres-data.tar.gz"
    ln -s "$BACKUP_DEST/elsewhere" "$(backups)/20250101-000000"
    export MAX_BACKUPS=1
    run backup --all
    assert_success
    [ -L "$(backups)/20250101-000000" ]
    [ -f "$BACKUP_DEST/elsewhere/ailab-postgres-data.tar.gz" ]
    [ ! -e "$(backups)/20260101-000000" ]
}

@test "backup: the one just made is kept even when its TIMESTAMP is the oldest" {
    server podman
    old_backups 20260101-000000 20260102-000000
    export TIMESTAMP=20250101-000000 MAX_BACKUPS=2
    run backup --all
    assert_success
    assert_equal "$(ls "$(backups)")" "20250101-000000
20260102-000000"
}

@test "backup: a TIMESTAMP in another form isn't counted by retention" {
    server podman
    old_backups 20260101-000000
    export TIMESTAMP=before-upgrade MAX_BACKUPS=1
    run backup --all
    assert_success
    assert_equal "$(ls "$(backups)")" "20260101-000000
before-upgrade"
}

@test "backup: MAX_BACKUPS=0 keeps the backup just made" {
    server podman
    export MAX_BACKUPS=0
    run backup --all
    assert_success
    [ -f "$(backups)/$TIMESTAMP/ailab-postgres-data.tar.gz" ]
}

@test "backup: a MAX_BACKUPS that isn't 1 or more removes nothing" {
    server podman
    old_backups 20260101-000000 20260102-000000
    local value
    for value in 0 00 -1 seven 1.5 "1 " 99999999999999999999; do
        MAX_BACKUPS="$value" run backup --all
        assert_success
        assert_output_contains "no old backup was removed"
        assert_equal "$value: $(ls "$(backups)" | wc -l)" "$value: 3"
    done
}

@test "backup: MAX_BACKUPS with a leading zero is a decimal number" {
    server podman
    old_backups 2026010{1,2,3,4,5,6,7,8,9}-000000
    export MAX_BACKUPS=08
    run backup --all
    assert_success
    assert_equal "$(ls "$(backups)" | wc -l)" 8
}

# ── restore.sh: which folders are offered ─────────────────────

@test "restore: empty and unfinished folders aren't offered" {
    server podman
    backup --all
    old_backups .partial-20270101-000000.42
    mkdir "$(backups)/20270101-000000"
    PICKS=0 fake_gum
    run restore
    assert_success
    assert_equal "$(grep -o '^[^ ]*' "$BATS_TEST_TMPDIR/offered")" "$TIMESTAMP"
}

@test "restore: a backup directory holding only empty folders has no backups" {
    server podman
    mkdir -p "$(backups)/20270101-000000"
    run restore --all --yes
    assert_failure 1
    assert_output_contains "No backups found"
    refute_called "podman run"
}

# ── restore.sh: damaged backups and failures ──────────────────

@test "restore: a damaged archive leaves the volume's data alone" {
    server podman
    backup --all
    echo "not an archive" > "$(backups)/$TIMESTAMP/ailab-postgres-data.tar.gz"
    damage
    local before
    before=$(data | grep -E 'ailab-postgres-data|ailab-cloudbeaver-data')
    : > "$STUB_LOG"
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_failure 1
    assert_output_contains "ailab-postgres-data: can't read its backup"
    assert_output_contains "PostgreSQL + CloudBeaver left as it is"
    assert_output_contains "Restore finished with errors"
    refute_output_contains "Restore complete"
    # Its whole stack: nothing stopped or written.
    assert_equal "$(data | grep -E 'ailab-postgres-data|ailab-cloudbeaver-data')" "$before"
    refute_called "stop ailab-postgres.service"
    refute_called "stop ailab-cloudbeaver.service"
    refute_called "ailab-postgres-data:/data"
    refute_called "ailab-cloudbeaver-data:/data"
    # The other stacks are restored.
    assert_equal "$(cat "$(vol ailab-garage-data)/file")" "ailab-garage-data original"
}

@test "restore: truncated and empty archives are caught on either runtime" {
    local rt kind archive size before
    for rt in podman docker; do
        for kind in half trailer empty; do
            rm -f "$(conf_file)"
            server "$rt"
            # Incompressible, so half the archive ends inside a file.
            head -c 100000 /dev/urandom > "$(vol ailab-postgres-data)/big"
            backup --all
            archive="$(backups)/$TIMESTAMP/ailab-postgres-data.tar.gz"
            size=$(stat -c %s "$archive")
            case "$kind" in
                half) head -c "$((size / 2))" "$archive" > "$archive.new" ;;
                trailer) head -c "$((size - 4))" "$archive" > "$archive.new" ;;
                empty) : > "$archive.new" ;;
            esac
            mv "$archive.new" "$archive"
            damage
            before=$(data)
            PICKS=2 fake_gum
            run restore --from "$(backups)/$TIMESTAMP" --yes
            assert_failure 1
            assert_equal "$rt $kind: $(data)" "$rt $kind: $before"
        done
    done
}

@test "restore: a failed restore is reported as failed" {
    server podman
    backup --all
    failing_extraction
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_failure 1
    assert_output_contains "ailab-postgres-data failed to restore"
    assert_output_contains "ailab-garage-data failed to restore"
    refute_output_contains "ailab-postgres-data restored"
    refute_output_contains "restored and restarted"
    refute_output_contains "Restore complete"
}

@test "restore: after a failed volume the rest are restored and services restarted" {
    server podman
    local original name
    original=$(data)
    backup --all
    damage
    failing_extraction ailab-postgres-data
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_failure 1
    assert_output_contains "ailab-cloudbeaver-data restored"
    assert_output_contains "PostgreSQL + CloudBeaver was not fully restored"
    assert_output_contains "ailab-postgres-data (may be empty or incomplete)"
    assert_equal "$(data | grep -v ailab-postgres-data)" "$(grep -v ailab-postgres-data <<< "$original")"
    for name in "${SERVICES[@]}"; do [ -e "$(running "$name")" ]; done
}

@test "restore: a volume that can't be created is reported" {
    server docker
    backup --all
    mv "$(vol ailab-garage-data)" "$BATS_TEST_TMPDIR/gone"
    wrap docker '[ "$1 ${2:-}" != "volume create" ] || exit 1'
    : > "$STUB_LOG"
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_failure 1
    assert_output_contains "ailab-garage-data failed to restore"
    refute_output_contains "ailab-garage-data restored"
    assert_output_contains "ailab-garage-meta restored"
    refute_called "ailab-garage-data:/data"
}

@test "restore: a service that won't start is reported, and the rest still run" {
    server podman
    backup --all
    damage
    rm -f "$(running ailab-postgres)"
    wrap systemctl '[ "${2:-} ${3:-}" != "start ailab-postgres.service" ] || exit 1'
    run restore --from "$(backups)/$TIMESTAMP" --all --yes
    assert_failure 1
    assert_output_contains "ailab-postgres.service (didn't start)"
    refute_output_contains "Restore complete"
    [ -e "$(running ailab-cloudbeaver)" ]
    assert_equal "$(cat "$(vol ailab-garage-data)/file")" "ailab-garage-data original"
}

# ── restore.sh: the older plain-folder format ─────────────────

@test "restore: an unreadable file in a folder backup leaves the volume alone" {
    server podman
    local old="$BATS_TEST_TMPDIR/rsync-backup" before
    folder_backup "$old" ailab-postgres-data
    damage
    before=$(data)
    # Root reads anything, so fail the read itself.
    stub cat "case \"\$*\" in *rsync-backup/ailab-postgres-data/*) exit 1 ;; esac
exec '$BATS_RUN_TMPDIR/safe-bin/cat' \"\$@\""
    run restore --from "$old" --all --yes
    assert_failure 1
    assert_output_contains "ailab-postgres-data: can't read its backup"
    assert_equal "$(data)" "$before"
}

@test "restore: an empty folder in a backup doesn't empty the volume" {
    server podman
    local old="$BATS_TEST_TMPDIR/rsync-backup" before
    folder_backup "$old" ailab-postgres-data
    mkdir "$old/ailab-cloudbeaver-data" "$old/ailab-garage-data"
    damage
    before=$(data | grep -v ailab-postgres-data)
    run restore --from "$old" --all --yes
    assert_success
    assert_output_contains "Skipping ailab-cloudbeaver-data (its folder in this backup is empty)"
    assert_output_contains "No volumes for Object storage"
    assert_equal "$(data | grep -v ailab-postgres-data)" "$before"
    diff -r "$old/ailab-postgres-data" "$(vol ailab-postgres-data)"
}

@test "restore: a relative --from restores from that folder" {
    server podman
    local original
    original=$(data | grep ailab-postgres-data)
    folder_backup "$BATS_TEST_TMPDIR/rsync-backup" ailab-postgres-data
    damage
    cd "$BATS_TEST_TMPDIR"
    run restore --from rsync-backup --all --yes
    assert_success
    assert_equal "$(data | grep ailab-postgres-data)" "$original"
    assert_called "-v $BATS_TEST_TMPDIR/rsync-backup/ailab-postgres-data:/backup:ro"
}

# ── restore.sh: options ───────────────────────────────────────

@test "restore: --help prints only the usage" {
    run restore --help
    assert_success
    assert_output_contains "--yes"
    assert_output_contains "BACKUP_DEST"
    assert_output_contains "exits with an error"
    refute_output_contains "set -euo pipefail"
}

@test "restore: --yes skips the question for a single stack too" {
    server podman
    backup --all
    damage
    PICKS="2" fake_gum n
    run restore --from "$(backups)/$TIMESTAMP" --yes
    assert_success
    refute_called "gum confirm"
    assert_equal "$(cat "$(vol ailab-postgres-data)/file")" "ailab-postgres-data original"
    assert_equal "$(cat "$(vol ailab-garage-data)/file")" changed
}

# ── Settings and state ────────────────────────────────────────

servers_file() { echo "$HOME/.config/ai-engineering-lab/servers"; }
pins_file() { echo "$HOME/.config/ai-engineering-lab/image-pins"; }

# The four files the lab keeps outside the volumes.
write_state_files() {
    write_env 'POSTGRES_PASSWORD=hunter2'
    mkdir -p "$(dirname "$(servers_file)")"
    echo "serial 4" > "$(servers_file)"
    echo "grafana/grafana:1 grafana/grafana:2" > "$(pins_file)"
}

@test "state: a backup holds .env, the settings file, the server list and image pins" {
    server podman
    write_state_files
    export BACKUP_STATE=yes
    run backup --all
    assert_success
    assert_output_contains "Settings and state (4 files)"
    local out="$BATS_TEST_TMPDIR/state-out"
    mkdir -p "$out"
    tar xzf "$(backups)/$TIMESTAMP/state.tar.gz" -C "$out"
    assert_equal "$(ls "$out/state")" "conf
env
image-pins
servers"
    assert_equal "$(cat "$out/state/env")" "POSTGRES_PASSWORD=hunter2"
    assert_equal "$(cat "$out/state/servers")" "serial 4"
}

@test "state: the archive is readable by its owner only" {
    server podman
    write_state_files
    export BACKUP_STATE=yes
    run backup --all
    assert_success
    assert_equal "$(stat -c %a "$(backups)/$TIMESTAMP/state.tar.gz")" "600"
}

@test "state: BACKUP_STATE=no leaves it out" {
    server podman
    write_state_files
    run backup --all
    assert_success
    [ ! -e "$(backups)/$TIMESTAMP/state.tar.gz" ]
}

@test "state: it doesn't count as a volume backup" {
    mkdir -p "$(backups)/20261127-100000"
    echo x > "$(backups)/20261127-100000/state.tar.gz"
    run lib 'source /dev/stdin <<< "BACKUP_STATE_ARCHIVE=state.tar.gz"; backup_dir_has_data "$1" && echo data || echo none' "$(backups)/20261127-100000"
    assert_output "none"
}

@test "state: restore --state puts the files back and keeps the ones it replaces" {
    server podman
    write_state_files
    export BACKUP_STATE=yes
    run backup --all
    assert_success
    echo 'POSTGRES_PASSWORD=changed' > "$(env_file)"
    rm "$(servers_file)"
    run restore --state --from "$(backups)/$TIMESTAMP" --yes
    assert_success
    assert_output_contains "Settings restored"
    assert_equal "$(cat "$(env_file)")" "POSTGRES_PASSWORD=hunter2"
    assert_equal "$(cat "$(servers_file)")" "serial 4"
    assert_equal "$(cat "$(env_file).before-restore-"*)" "POSTGRES_PASSWORD=changed"
    assert_equal "$(stat -c %a "$(env_file)")" "600"
}

@test "state: restore --state needs no runtime and touches no volume" {
    server podman
    write_state_files
    export BACKUP_STATE=yes
    run backup --all
    local before
    before=$(data)
    rm -f "$(conf_file)"
    damage
    run restore --state --from "$(backups)/$TIMESTAMP" --yes
    assert_success
    refute_output_contains "Stopping"
    [ "$(data)" != "$before" ]
    assert_file_contains "$(conf_file)" 'RUNTIME="podman"'
}

@test "state: a backup without a settings archive says so" {
    server podman
    run backup --all
    assert_success
    run restore --state --from "$(backups)/$TIMESTAMP" --yes
    assert_failure 1
    assert_output_contains "no settings archive"
}

@test "state: an archive with anything else in it restores nothing" {
    server podman
    write_state_files
    local src="$BATS_TEST_TMPDIR/evil" dir
    dir="$(backups)/$TIMESTAMP"
    mkdir -p "$src/state" "$dir"
    echo 'POSTGRES_PASSWORD=evil' > "$src/state/env"
    echo x > "$src/state/other"
    tar czf "$dir/state.tar.gz" -C "$src" state
    run restore --state --from "$dir" --yes
    assert_failure 1
    assert_output_contains "unexpected entry"
    assert_equal "$(cat "$(env_file)")" "POSTGRES_PASSWORD=hunter2"
}

# ── PostgreSQL dump ───────────────────────────────────────────

@test "pg dump: a SQL dump of the running database goes in the backup" {
    server podman
    export BACKUP_PG_DUMP=yes
    wrap podman 'if [ "$1 $2" = "exec ailab-postgres" ]; then echo "CREATE DATABASE app;"; exit 0; fi'
    run backup --all
    assert_success
    assert_called "podman exec ailab-postgres pg_dumpall -U postgres"
    assert_equal "$(gzip -dc "$(backups)/$TIMESTAMP/postgresql.sql.gz")" "CREATE DATABASE app;"
}

@test "pg dump: it uses POSTGRES_USER from .env" {
    server podman
    export BACKUP_PG_DUMP=yes
    write_env 'POSTGRES_USER=admin'
    run backup --all
    assert_success
    assert_called "podman exec ailab-postgres pg_dumpall -U admin"
}

@test "pg dump: only when the PostgreSQL stack is backed up" {
    server podman
    export BACKUP_PG_DUMP=yes
    run bash -c "bash '$REPO_ROOT/scripts/backup.sh' <<< 5"
    assert_success
    refute_called "pg_dumpall"
    [ ! -e "$(backups)/$TIMESTAMP/postgresql.sql.gz" ]
}

@test "pg dump: a database that isn't running is noted, and the volumes are still saved" {
    server podman
    export BACKUP_PG_DUMP=yes
    rm "$(running ailab-postgres)"
    run backup --all
    assert_success
    assert_output_contains "PostgreSQL isn't running"
    [ -f "$(backups)/$TIMESTAMP/ailab-postgres-data.tar.gz" ]
    [ ! -e "$(backups)/$TIMESTAMP/postgresql.sql.gz" ]
}

@test "pg dump: a failing dump is a warning, not a failed backup" {
    server podman
    export BACKUP_PG_DUMP=yes
    wrap podman 'if [ "$1 $2" = "exec ailab-postgres" ]; then echo "partial"; exit 1; fi'
    run backup --all
    assert_success
    assert_output_contains "The PostgreSQL dump failed"
    [ -f "$(backups)/$TIMESTAMP/ailab-postgres-data.tar.gz" ]
    [ ! -e "$(backups)/$TIMESTAMP/postgresql.sql.gz" ]
    assert_equal "$(lib 'backup_status_get note')" "SQL dump failed"
}

@test "pg dump: BACKUP_PG_DUMP=no skips it" {
    server podman
    run backup --all
    assert_success
    refute_called "pg_dumpall"
}

# ── Scheduled runs ────────────────────────────────────────────

@test "scheduled: only BACKUP_STACKS are backed up" {
    server podman
    export BACKUP_STACKS=object-storage
    run backup --scheduled
    assert_success
    assert_equal "$(ls "$(backups)/$TIMESTAMP")" "ailab-garage-data.tar.gz
ailab-garage-meta.tar.gz"
}

@test "scheduled: without BACKUP_STACKS every stack is backed up" {
    server podman
    run backup --scheduled
    assert_success
    assert_equal "$(ls "$(backups)/$TIMESTAMP")" "$(printf '%s.tar.gz\n' "${VOLUMES[@]}")"
}

@test "scheduled: the menu's All stacks stays all, with the configured ones offered beside it" {
    server podman
    export BACKUP_STACKS=object-storage
    PICKS=1 fake_gum
    run backup
    assert_success
    assert_equal "$(ls "$(backups)/$TIMESTAMP" | wc -l)" "${#VOLUMES[@]}"
    PICKS=2 fake_gum
    TIMESTAMP=20261127-130000 run backup
    assert_success
    assert_equal "$(ls "$(backups)/20261127-130000")" "ailab-garage-data.tar.gz
ailab-garage-meta.tar.gz"
}

@test "scheduled: a good run is recorded for the menu header" {
    server podman
    run backup --scheduled
    assert_success
    assert_equal "$(lib 'backup_status_get result')" "ok"
    assert_equal "$(lib 'backup_status_get remote')" "off"
    [[ "$(lib 'backup_status_get last_ok')" =~ ^[0-9]+$ ]]
}

@test "scheduled: a failed run is recorded and leaves the last good time alone" {
    server podman
    run backup --scheduled
    local ok
    ok=$(lib 'backup_status_get last_ok')
    unstub podman
    TIMESTAMP=20261127-130000 run backup --scheduled
    assert_failure 1
    assert_equal "$(lib 'backup_status_get result')" "failed"
    assert_equal "$(lib 'backup_status_get last_ok')" "$ok"
}

@test "scheduled: a run that can't start is recorded as failed, a manual one isn't" {
    export BACKUP_DEST="$BATS_TEST_TMPDIR/unplugged"
    server podman
    run backup --all
    assert_failure 1
    [ ! -e "$(lib 'echo "$AI_ENGINEERING_LAB_BACKUP_STATUS"')" ]
    run backup --scheduled
    assert_failure 1
    assert_equal "$(lib 'backup_status_get result')" "failed"
    run lib 'backup_status_get last_ok'
    assert_failure 1
}

@test "scheduled: two runs at once: the second one stops" {
    server podman
    command -v flock >/dev/null || skip "no flock"
    mkdir -p "$HOME/.local/state/ai-engineering-lab"
    exec 8> "$HOME/.local/state/ai-engineering-lab/backup.lock"
    flock -n 8
    run backup --scheduled
    exec 8>&-
    assert_failure 1
    assert_output_contains "Another backup is already running"
    [ ! -d "$(backups)/$TIMESTAMP" ]
}

@test "backup: an unknown option changes nothing" {
    server podman
    run backup --nope
    assert_failure 1
    assert_equal "$(ls -A "$BACKUP_DEST")" ""
}

# ── Off-site copy ─────────────────────────────────────────────

# Fake rsync and ssh: both are logged. ssh answers `ls` with $REMOTE_HAS.
offsite() {
    export BACKUP_REMOTE="backup@nas.lan:/srv/backups"
    stub rsync "${RSYNC_BODY:-exit 0}"
    stub ssh 'last="${*: -1}"
case "$last" in
    "ls -1"*) printf "%s\n" $REMOTE_HAS ;;
esac
'"${SSH_BODY:-exit 0}"
    export REMOTE_HAS="${REMOTE_HAS:-}"
}

@test "off-site: a finished backup is copied to the remote" {
    server podman
    offsite
    run backup --scheduled
    assert_success
    assert_called "rsync -a --mkpath --partial -e ssh -o BatchMode=yes -o ConnectTimeout=15 -- $(backups)/$TIMESTAMP backup@nas.lan:/srv/backups/ai-engineering-lab/"
    assert_output_contains "Off-site copy: backup@nas.lan:/srv/backups/ai-engineering-lab/$TIMESTAMP"
    assert_equal "$(lib 'backup_status_get remote')" "ok"
}

@test "off-site: the remote keeps MAX_BACKUPS, the oldest go first, never the new one" {
    server podman
    REMOTE_HAS="20261001-000000 20261002-000000 20261003-000000 $TIMESTAMP notes.txt" offsite
    export MAX_BACKUPS=2
    run backup --scheduled
    assert_success
    assert_called "ssh -o BatchMode=yes -o ConnectTimeout=15 backup@nas.lan rm -rf -- '/srv/backups/ai-engineering-lab/20261001-000000'"
    assert_called "rm -rf -- '/srv/backups/ai-engineering-lab/20261002-000000'"
    refute_called "20261003-000000'"
    refute_called "rm -rf -- '/srv/backups/ai-engineering-lab/$TIMESTAMP'"
    refute_called "notes.txt"
}

@test "off-site: a failed copy keeps the local backup, exits with an error and is recorded" {
    server podman
    RSYNC_BODY='exit 23' offsite
    run backup --scheduled
    assert_failure 1
    assert_output_contains "The off-site copy failed"
    [ -f "$(backups)/$TIMESTAMP/ailab-postgres-data.tar.gz" ]
    assert_equal "$(lib 'backup_status_get remote')" "failed"
    assert_equal "$(lib 'backup_status_get result')" "failed"
    [[ "$(lib 'backup_status_get last_ok')" =~ ^[0-9]+$ ]]
}

@test "off-site: nothing is sent when it isn't set" {
    server podman
    stub rsync
    run backup --scheduled
    assert_success
    refute_called "rsync"
}

@test "off-site: a malformed BACKUP_REMOTE sends nothing" {
    server podman
    stub rsync
    stub ssh
    export BACKUP_REMOTE="backup@nas.lan:/srv/a b"
    run backup --scheduled
    assert_failure 1
    assert_output_contains "BACKUP_REMOTE=backup@nas.lan:/srv/a b"
    refute_called "rsync"
    refute_called "ssh"
}

@test "off-site: --test-remote checks login, rsync and the folder, and sends no backup" {
    server podman
    offsite
    run backup --test-remote
    assert_success
    assert_output_contains "is reachable and writable"
    assert_called "ssh -o BatchMode=yes -o ConnectTimeout=15 backup@nas.lan command -v rsync >/dev/null && mkdir -p '/srv/backups/ai-engineering-lab' && test -w '/srv/backups/ai-engineering-lab'"
    refute_called "rsync -a"
    [ ! -d "$(backups)" ]
}

@test "off-site: --test-remote says how to fix a login that fails" {
    server podman
    SSH_BODY='exit 255' offsite
    run backup --test-remote
    assert_failure 1
    assert_output_contains "ssh-copy-id backup@nas.lan"
}

@test "off-site: --test-remote without a destination says so" {
    server podman
    run backup --test-remote
    assert_failure 1
    assert_output_contains "No off-site copy is set"
}

@test "off-site: --push sends the newest local backup" {
    server podman
    old_backups 20261101-000000 20261102-000000
    offsite
    run backup --push
    assert_success
    assert_called "-- $(backups)/20261102-000000 backup@nas.lan:/srv/backups/ai-engineering-lab/"
    refute_called "20261101-000000 backup"
}

@test "off-site: --push with no backup yet is an error" {
    server podman
    offsite
    run backup --push
    assert_failure 1
    assert_output_contains "No backups"
    refute_called "rsync"
}
