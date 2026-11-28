#!/usr/bin/env bats
# Image pins: the versions upgrade.sh chose on this server, kept outside the
# repo and applied to STACK_IMAGES and to deployed definition files.
#
# Single-quoted code runs later, in a stub or in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

# ── Fixtures ──────────────────────────────────────────────────

PG=docker.io/library/postgres:17
PG_NEW=docker.io/library/postgres:18.1
CADDY=docker.io/library/caddy:2.11.2-alpine
CADDY_NEW=docker.io/library/caddy:2.12.0-alpine

pins() { echo "$HOME/.config/ai-engineering-lab/image-pins"; }
# write_pins "<default> <chosen>"... — one line each.
write_pins() { _append "$(pins)" "$@"; }

# upgrade <snippet> [args...] — lib, with upgrade.sh's pin helpers defined.
upgrade() {
    local defs
    defs=$(fns scripts/upgrade.sh image_base image_tag detect_oci_version record_upgrade \
        upgrade_image upgrade_stack) || return 1
    lib "$defs"$'\n'"$1" "${@:2}"
}

# deployed <file> <image> — a deployed definition naming an image.
deployed() {
    mkdir -p "$(dirname "$1")"
    case "$1" in
        *.yaml) printf 'services:\n  x:\n    image: %s\n' "$2" > "$1" ;;
        *) printf '[Container]\nImage=%s\n' "$2" > "$1" ;;
    esac
}

# ── pinned_image, pin_default_of ──────────────────────────────

@test "without a pin file a ref is itself" {
    run lib 'pinned_image "$1"; pin_default_of "$1"' "$PG"
    assert_success
    assert_output "$PG
$PG"
    [ ! -e "$(pins)" ]
}

@test "a pinned default maps to the chosen ref, and back" {
    write_pins "$PG $PG_NEW" "$CADDY $CADDY_NEW"
    run lib 'pinned_image "$1"; pin_default_of "$2"' "$PG" "$PG_NEW"
    assert_output "$PG_NEW
$PG"
}

@test "refs without a pin stay as they are" {
    write_pins "$PG $PG_NEW"
    run lib 'pinned_image "$1"; pin_default_of "$1"; pinned_image "$2"' "$CADDY" "$PG.6"
    assert_output "$CADDY
$CADDY
$PG.6"
}

@test "only whole refs match" {
    write_pins "$PG $PG_NEW"
    run lib 'pinned_image docker.io/library/postgres:1; pinned_image postgres:17
        pin_default_of docker.io/library/postgres:18'
    assert_output "docker.io/library/postgres:1
postgres:17
docker.io/library/postgres:18"
}

@test "the last pin for a ref wins, with or without a final newline" {
    write_pins "$PG first" "$PG second"
    printf '%s third' "$PG" >> "$(pins)"
    run lib 'pinned_image "$1"; pin_default_of third' "$PG"
    assert_output "third
$PG"
}

# ── set_image_pin ─────────────────────────────────────────────

@test "set_image_pin creates the file and its folder" {
    run lib 'set_image_pin "$1" "$2"' "$PG" "$PG_NEW"
    assert_success
    assert_equal "$(cat "$(pins)")" "$PG $PG_NEW"
}

@test "set_image_pin replaces a default's pin and keeps the others" {
    write_pins "$PG old" "$CADDY $CADDY_NEW" "$PG older"
    run lib 'set_image_pin "$1" "$2"' "$PG" "$PG_NEW"
    assert_success
    assert_equal "$(cat "$(pins)")" "$CADDY $CADDY_NEW
$PG $PG_NEW"
}

@test "choosing the default drops its pin" {
    write_pins "$PG $PG_NEW" "$CADDY $CADDY_NEW"
    run lib 'set_image_pin "$1" "$1"; pinned_image "$1"' "$PG"
    assert_success
    assert_output "$PG"
    assert_equal "$(cat "$(pins)")" "$CADDY $CADDY_NEW"
    run lib 'set_image_pin "$1" "$1"' "$CADDY"
    assert_success
    assert_equal "$(cat "$(pins)")" ""
}

@test "choosing the default with no pin file leaves no pins" {
    run lib 'set_image_pin "$1" "$1"' "$PG"
    assert_success
    assert_equal "$(cat "$(pins)")" ""
}

@test "setting a pin leaves no temporary file" {
    run lib 'set_image_pin "$1" "$2"; set_image_pin "$1" "$1"' "$PG" "$PG_NEW"
    assert_success
    assert_equal "$(ls -A "$(dirname "$(pins)")")" image-pins
}

# The new file is moved into place, so a failure part way keeps the old one.
@test "a pin that can't be written keeps the old file" {
    write_pins "$PG old"
    stub mv 'exit 1'
    run lib 'set_image_pin "$1" "$2"' "$PG" "$PG_NEW"
    assert_failure
    assert_equal "$(cat "$(pins)")" "$PG old"
}

# ── STACK_IMAGES ──────────────────────────────────────────────

images() { lib 'for s in "${STACK_ORDER[@]}"; do echo "$s ${STACK_IMAGES[$s]}"; done' "$@"; }

@test "loading the library maps STACK_IMAGES through the pins" {
    run images
    local unpinned="$output"
    write_pins "$PG $PG_NEW" "$CADDY $CADDY_NEW"
    run images
    assert_success
    assert_output "$(sed "s|$PG,|$PG_NEW,|; s|$CADDY|$CADDY_NEW|" <<< "$unpinned")"
    assert_output_contains "postgresql $PG_NEW,docker.io/dpage/pgadmin4:"
    assert_output_contains "dashboard $CADDY_NEW"
    assert_output_contains "caddy-proxy $CADDY_NEW"
}

@test "a stale pin changes nothing, even one starting where another ends" {
    # 17 is pinned on; an older pin once chose something from that choice.
    write_pins "$PG $PG_NEW" "$PG_NEW older:1"
    run lib 'pinned_image "$1"; pinned_image "$2"; pin_default_of older:1
        pin_stack_images; echo "${STACK_IMAGES[postgresql]%%,*}"
        printf "%s\n" "$1" > "$HOME/file"; apply_image_pins "$HOME/file"; cat "$HOME/file"' \
        "$PG" "$PG_NEW"
    assert_success
    assert_output "$PG_NEW
$PG_NEW
older:1
$PG_NEW
$PG_NEW"
}

@test "both runtimes' default images can be pinned" {
    run lib 'for rt in podman docker; do
            act_as_runtime "$rt"
            for csv in "${STACK_IMAGES[@]}"; do
                IFS=, read -ra refs <<< "$csv"
                for ref in "${refs[@]}"; do is_default_image "$ref" || echo "$rt $ref"; done
            done
        done
        ! is_default_image "" && ! is_default_image nothing:1'
    assert_success
    assert_output ""
}

@test "a pin whose default the repo no longer uses is ignored" {
    run images
    local unpinned="$output"
    write_pins "docker.io/library/postgres:16 $PG_NEW"
    run images
    assert_output "$unpinned"
}

@test "pinning again changes nothing" {
    write_pins "$PG $PG_NEW" "$CADDY $CADDY_NEW"
    run lib 'before=$(declare -p STACK_IMAGES); pin_stack_images; pin_stack_images
        [ "$before" = "$(declare -p STACK_IMAGES)" ]'
    assert_success
}

@test "pins follow a change of runtime, on shared and runtime-only images" {
    local exporter=quay.io/navidys/prometheus-podman-exporter:v1.14.1
    local cadvisor=gcr.io/cadvisor/cadvisor:v0.52.1
    local grafana=docker.io/grafana/grafana:11.6.0
    write_pins "$exporter exporter:new" "$cadvisor cadvisor:new" "$grafana grafana:new" "$PG $PG_NEW"
    run lib 'for rt in docker podman docker; do
            act_as_runtime "$rt"; echo "$rt ${STACK_IMAGES[monitoring]} ${STACK_IMAGES[postgresql]%%,*}"
        done'
    assert_success
    local docker="docker docker.io/prom/prometheus:v3.3.0,docker.io/prom/node-exporter:v1.9.0,cadvisor:new,grafana:new $PG_NEW"
    assert_output "$docker
podman docker.io/prom/prometheus:v3.3.0,docker.io/prom/node-exporter:v1.9.0,exporter:new,grafana:new $PG_NEW
$docker"
}

@test "swap_stack_image replaces a whole entry in every stack that uses it" {
    run lib 'swap_stack_image "$1" "$2"
        echo "${STACK_IMAGES[dashboard]}"; echo "${STACK_IMAGES[caddy-proxy]}"
        echo "${STACK_IMAGES[postgresql]%%,*}"' "$CADDY" "$CADDY_NEW"
    assert_output "$CADDY_NEW
$CADDY_NEW
$PG"
}

@test "swap_stack_image ignores part of a ref and unknown refs" {
    run lib 'before=$(declare -p STACK_IMAGES)
        swap_stack_image docker.io/library/postgres:1 x; swap_stack_image nothing:1 x
        [ "$before" = "$(declare -p STACK_IMAGES)" ]'
    assert_success
}

# ── replace_image_ref ─────────────────────────────────────────

# replaced <old> <new> <line> — the line after replacing in a file holding it.
replaced() {
    printf '%s\n' "$3" > "$BATS_TEST_TMPDIR/file"
    lib 'replace_image_ref "$1" "$2" "$3"; cat "$3"' "$1" "$2" "$BATS_TEST_TMPDIR/file"
}

@test "replace_image_ref rewrites the ref wherever it ends cleanly" {
    local line
    while IFS= read -r line; do
        run replaced "$PG" NEW "$line"
        assert_success
        assert_output "${line//$PG/NEW}"
    done << EOF
Image=$PG
    image: $PG
    image: "$PG"
    image: '$PG'
$PG # the database
$PG,$CADDY
$PG $PG
EOF
}

@test "replace_image_ref leaves longer refs alone" {
    local suffix
    for suffix in .6 6 -alpine _fips a; do
        run replaced "$PG" NEW "Image=$PG$suffix"
        assert_output "Image=$PG$suffix"
    done
}

@test "dots and other characters in a ref are literal" {
    run replaced "$PG" NEW "Image=dockerXio/library/postgres:17"
    assert_output "Image=dockerXio/library/postgres:17"
    run replaced "reg.io/a+b:1.0" NEW "Image=reg.io/a+b:1.0 reg.io/aab:1.0 reg.io/a+b:1x0"
    assert_output "Image=NEW reg.io/aab:1.0 reg.io/a+b:1x0"
}

@test "replace_image_ref edits every named file, and only those" {
    local dir="$BATS_TEST_TMPDIR/files" before
    deployed "$dir/a.container" "$PG"
    deployed "$dir/b.yaml" "$PG"
    deployed "$dir/c.container" "$CADDY"
    deployed "$dir/d.container" "$PG"
    before=$(md5sum "$dir/c.container" "$dir/d.container")
    run lib 'replace_image_ref "$1" "$2" "$3"/{a.container,b.yaml,c.container,missing}' \
        "$PG" "$PG_NEW" "$dir"
    assert_success
    assert_file_contains "$dir/a.container" "Image=$PG_NEW"
    assert_file_contains "$dir/b.yaml" "image: $PG_NEW"
    assert_equal "$(md5sum "$dir/c.container" "$dir/d.container")" "$before"
    [ ! -e "$dir/missing" ]
}

# ── apply_image_pins ──────────────────────────────────────────

@test "apply_image_pins applies every pin to the files" {
    local dir="$BATS_TEST_TMPDIR/files"
    deployed "$dir/a.container" "$PG"
    deployed "$dir/b.yaml" "$CADDY"
    write_pins "$PG $PG_NEW" "$CADDY $CADDY_NEW"
    run lib 'apply_image_pins "$1"/*; echo done' "$dir"
    assert_success
    assert_output "done"
    assert_file_contains "$dir/a.container" "Image=$PG_NEW"
    assert_file_contains "$dir/b.yaml" "image: $CADDY_NEW"
}

@test "the last of several pins for a ref is the one applied to files" {
    local file="$BATS_TEST_TMPDIR/a.container"
    deployed "$file" "$PG"
    write_pins "$PG first:1" "$PG $PG_NEW"
    run lib 'apply_image_pins "$1"' "$file"
    assert_success
    assert_file_contains "$file" "Image=$PG_NEW"
}

@test "apply_image_pins twice is the same as once" {
    local file="$BATS_TEST_TMPDIR/a.container" once
    deployed "$file" "$PG"
    write_pins "$PG $PG_NEW"
    run lib 'apply_image_pins "$1"' "$file"
    once=$(cat "$file")
    run lib 'apply_image_pins "$1"' "$file"
    assert_success
    assert_equal "$(cat "$file")" "$once"
}

@test "without pins, or with an empty or stale pin file, files are untouched" {
    local file="$BATS_TEST_TMPDIR/a.container" before
    deployed "$file" "$PG"
    before=$(md5sum "$file")
    run lib 'apply_image_pins "$1"; echo done' "$file"
    assert_output "done"
    mkdir -p "$(dirname "$(pins)")"
    : > "$(pins)"
    run lib 'apply_image_pins "$1"; echo done' "$file"
    assert_success
    assert_output "done"
    write_pins "docker.io/library/postgres:16 $PG_NEW"
    run lib 'apply_image_pins "$1"; echo done' "$file"
    assert_success
    assert_output "done"
    assert_equal "$(md5sum "$file")" "$before"
}

@test "a malformed line before a good pin is skipped" {
    local file="$BATS_TEST_TMPDIR/a.container"
    deployed "$file" "$PG"
    write_pins "" "only-a-default" "$PG $PG_NEW"
    run lib 'apply_image_pins "$1"; echo done' "$file"
    assert_success
    assert_output "done"
    assert_file_contains "$file" "Image=$PG_NEW"
}

@test "staging a stack deploys it with the pinned versions" {
    use_runtime podman
    write_pins "$PG $PG_NEW"
    run lib 'stage_stack postgresql'
    assert_success
    assert_file_contains "$QUADLET_DIR/postgresql.container" "Image=$PG_NEW"
    use_runtime docker
    run lib 'stage_stack postgresql'
    assert_success
    assert_file_contains "$(compose_dir)/postgresql/compose.yaml" "image: $PG_NEW"
}

# ── upgrade.sh's helpers ──────────────────────────────────────

@test "image_base and image_tag split a ref at its tag" {
    run upgrade 'image_base "$1"; image_tag "$1"; image_base "$2"; image_tag "$2"' \
        "$CADDY" docker.io/library/caddy
    assert_output "docker.io/library/caddy
2.11.2-alpine
docker.io/library/caddy
latest"
    run upgrade 'image_base localhost:5000/app:1; image_tag localhost:5000/app:1'
    assert_output "localhost:5000/app
1"
}

@test "detect_oci_version reads the image's version label" {
    use_runtime podman
    fake_runtime podman "" 'echo 18.1'
    run upgrade 'detect_oci_version "$1"' "$PG"
    assert_success
    assert_output 18.1
    assert_called "podman image inspect $PG --format {{index .Labels \"org.opencontainers.image.version\"}}"
}

@test "detect_oci_version is empty without a label or an image" {
    use_runtime podman
    run upgrade 'detect_oci_version x:1; echo end'
    assert_output end
    fake_runtime podman "" 'echo "no such image" >&2; exit 125'
    run upgrade 'detect_oci_version x:1; echo end'
    assert_success
    assert_output end
}

@test "recording an upgrade pins it and updates the deployed quadlets" {
    use_runtime podman
    local quadlet="$QUADLET_DIR/postgresql.container"
    deployed "$quadlet" "$PG"
    deployed "$QUADLET_DIR/dashboard.container" "$CADDY"
    run upgrade 'record_upgrade "$1" "$2"; echo "${STACK_IMAGES[postgresql]%%,*}"' "$PG" "$PG_NEW"
    assert_success
    assert_output_contains "Updated $quadlet"
    assert_equal "${lines[-1]}" "$PG_NEW"
    assert_equal "$(cat "$(pins)")" "$PG $PG_NEW"
    assert_file_contains "$quadlet" "Image=$PG_NEW"
    assert_file_contains "$QUADLET_DIR/dashboard.container" "Image=$CADDY"
}

@test "recording an upgrade under Docker updates the stacks' compose folders" {
    use_runtime docker
    local compose override
    compose="$(compose_dir)/postgresql/compose.yaml"
    override="$(compose_dir)/postgresql/extra.yaml"
    deployed "$compose" "$PG"
    deployed "$override" "$PG"
    run upgrade 'record_upgrade "$1" "$2"' "$PG" "$PG_NEW"
    assert_success
    assert_output_contains "Updated $compose"
    assert_file_contains "$compose" "image: $PG_NEW"
    assert_file_contains "$override" "image: $PG_NEW"
}

@test "an image two stacks share is updated in both" {
    use_runtime podman
    deployed "$QUADLET_DIR/dashboard.container" "$CADDY"
    deployed "$QUADLET_DIR/caddy-proxy.container" "$CADDY"
    run upgrade 'record_upgrade "$1" "$2"' "$CADDY" "$CADDY_NEW"
    assert_success
    assert_file_contains "$QUADLET_DIR/dashboard.container" "Image=$CADDY_NEW"
    assert_file_contains "$QUADLET_DIR/caddy-proxy.container" "Image=$CADDY_NEW"
}

@test "recording an upgrade leaves parked stacks and the other runtime alone" {
    local parked compose before
    parked="$HOME/.config/ai-engineering-lab/parked/podman/postgresql/postgresql.container"
    compose="$(compose_dir)/postgresql/compose.yaml"
    deployed "$parked" "$PG"
    deployed "$compose" "$PG"
    deployed "$QUADLET_DIR/postgresql.container" "$PG"

    use_runtime podman
    before=$(md5sum "$parked" "$compose")
    run upgrade 'record_upgrade "$1" "$2"' "$PG" "$PG_NEW"
    assert_success
    assert_equal "$(md5sum "$parked" "$compose")" "$before"

    deployed "$QUADLET_DIR/postgresql.container" "$PG"
    rm "$(pins)"
    before=$(md5sum "$parked" "$QUADLET_DIR/postgresql.container")
    run upgrade 'act_as_runtime docker; record_upgrade "$1" "$2"' "$PG" "$PG_NEW"
    assert_success
    assert_equal "$(md5sum "$parked" "$QUADLET_DIR/postgresql.container")" "$before"
    assert_file_contains "$compose" "image: $PG_NEW"
}

@test "a second upgrade moves the same pin on" {
    deployed "$QUADLET_DIR/postgresql.container" "$PG_NEW"
    write_pins "$PG $PG_NEW"
    run upgrade 'record_upgrade "$1" next:19' "$PG_NEW"
    assert_success
    assert_equal "$(cat "$(pins)")" "$PG next:19"
    assert_file_contains "$QUADLET_DIR/postgresql.container" "Image=next:19"
}

@test "upgrading back to the repo's default drops the pin" {
    deployed "$QUADLET_DIR/postgresql.container" "$PG_NEW"
    write_pins "$PG $PG_NEW"
    run upgrade 'record_upgrade "$1" "$2"' "$PG_NEW" "$PG"
    assert_success
    assert_equal "$(cat "$(pins)")" ""
    assert_file_contains "$QUADLET_DIR/postgresql.container" "Image=$PG"
}

@test "an upgrade with nothing deployed is still recorded" {
    run upgrade 'record_upgrade "$1" "$2"' "$PG" "$PG_NEW"
    assert_success
    assert_output_contains "(no deployed files referenced $PG)"
    assert_equal "$(cat "$(pins)")" "$PG $PG_NEW"
}

@test "recording an upgrade leaves other files in the quadlet dir alone" {
    mkdir -p "$QUADLET_DIR"
    echo "image=$PG" > "$QUADLET_DIR/notes.txt"
    echo "$PG" > "$QUADLET_DIR/.env"
    run upgrade 'record_upgrade "$1" "$2"' "$PG" "$PG_NEW"
    assert_success
    assert_equal "$(cat "$QUADLET_DIR/notes.txt")" "image=$PG"
    assert_equal "$(cat "$QUADLET_DIR/.env")" "$PG"
}

# ── Stale and hand-edited pins ────────────────────────────────

@test "an upgrade after the repo caught up with a pin stays pinned" {
    use_runtime podman
    # This server once upgraded 16 → 17; the repo's default is now 17.
    write_pins "docker.io/library/postgres:16 $PG"
    run upgrade 'record_upgrade "$1" "$2"' "$PG" "$PG_NEW"
    assert_success
    run lib 'pinned_image "$1"; echo "${STACK_IMAGES[postgresql]%%,*}"
        stage_stack postgresql >/dev/null' "$PG"
    assert_success
    assert_output "$PG_NEW
$PG_NEW"
    assert_file_contains "$QUADLET_DIR/postgresql.container" "Image=$PG_NEW"
}

@test "recording an upgrade leaves the user's own quadlets alone" {
    use_runtime podman
    deployed "$QUADLET_DIR/postgresql.container" "$PG"
    deployed "$QUADLET_DIR/my-database.container" "$PG"
    run upgrade 'record_upgrade "$1" "$2"' "$PG" "$PG_NEW"
    assert_success
    refute_output_contains my-database
    assert_file_contains "$QUADLET_DIR/my-database.container" "Image=$PG"
    assert_equal "$(grep -c "$PG_NEW" "$QUADLET_DIR/my-database.container")" 0
}

@test "recording an upgrade leaves the user's own compose projects alone" {
    use_runtime docker
    local mine
    mine="$(compose_dir)/my-project/compose.yaml"
    deployed "$mine" "$PG"
    run upgrade 'record_upgrade "$1" "$2"' "$PG" "$PG_NEW"
    assert_success
    assert_output_contains "(no deployed files referenced $PG)"
    assert_file_contains "$mine" "image: $PG"
}

@test "a pin file line that isn't a pin doesn't stop a script" {
    local file="$BATS_TEST_TMPDIR/a.container" last
    for last in "" "only-a-default" "   "; do
        deployed "$file" "$PG"
        rm -f "$(pins)"
        write_pins "$PG $PG_NEW" "$last"
        run lib 'apply_image_pins "$1"; echo done' "$file"
        assert_success
        assert_output "done"
        assert_file_contains "$file" "Image=$PG_NEW"
    done
}

@test "a last pin without a newline is applied to files too" {
    local file="$BATS_TEST_TMPDIR/a.container"
    deployed "$file" "$PG"
    write_pins "$CADDY $CADDY_NEW"
    printf '%s %s' "$PG" "$PG_NEW" >> "$(pins)"
    run lib 'apply_image_pins "$1"; echo done' "$file"
    assert_success
    assert_output "done"
    assert_file_contains "$file" "Image=$PG_NEW"
}

# ── PostgreSQL's version ──────────────────────────────────────

PGADMIN=docker.io/dpage/pgadmin4:9.12
PG_LATEST=docker.io/library/postgres:latest

@test "upgrade doesn't change PostgreSQL's version" {
    use_runtime podman
    local ref
    for ref in "$PG" "$PG.6"; do
        run upgrade 'upgrade_image "$1"' "$ref"
        assert_success
        assert_output_contains "Keeping $ref"
        assert_output_contains "Update"
    done
    refute_called "podman pull"
    [ ! -e "$(pins)" ]
}

@test "upgrading the PostgreSQL stack still upgrades pgAdmin" {
    podman_host
    run upgrade 'upgrade_stack postgresql'
    assert_success
    assert_called "podman pull docker.io/dpage/pgadmin4:latest"
    refute_called "postgres:latest"
    assert_equal "$(cat "$(pins)")" "$PGADMIN docker.io/dpage/pgadmin4:latest"
    assert_file_contains "$QUADLET_DIR/postgresql.container" "Image=$PG"
}

# latest_pinned podman|docker — a host that upgraded PostgreSQL to :latest.
latest_pinned() {
    "$1"
    write_pins "$PG $PG_LATEST" "$CADDY $CADDY_NEW"
    local f
    for f in "$QUADLET_DIR/postgresql.container" "$(compose_dir)/postgresql/compose.yaml"; do
        if [ -f "$f" ]; then sed -i "s|$PG\$|$PG_LATEST|" "$f"; fi
    done
}

@test "a pin to postgres:latest is removed and the stack put back" {
    latest_pinned podman_host
    assert_file_contains "$QUADLET_DIR/postgresql.container" "Image=$PG_LATEST"
    deployed "$QUADLET_DIR/my-database.container" "$PG_LATEST"
    run lib 'drop_postgres_latest_pin
        echo "$POSTGRES_PIN_DROPPED ${STACK_IMAGES[postgresql]%%,*}"'
    assert_success
    assert_output_contains "Removed the saved pin that moved $PG to $PG_LATEST"
    assert_output_contains "PostgreSQL is back on $PG."
    assert_equal "${lines[-1]}" "true $PG"
    assert_equal "$(cat "$(pins)")" "$CADDY $CADDY_NEW"
    assert_file_contains "$QUADLET_DIR/postgresql.container" "Image=$PG"
    assert_file_contains "$QUADLET_DIR/my-database.container" "Image=$PG_LATEST"
    assert_called "systemctl --user daemon-reload"
}

@test "under Docker the compose file is put back, without systemd" {
    latest_pinned docker_host
    assert_file_contains "$(compose_dir)/postgresql/compose.yaml" "image: $PG_LATEST"
    run lib 'drop_postgres_latest_pin'
    assert_success
    assert_file_contains "$(compose_dir)/postgresql/compose.yaml" "image: $PG"
    refute_called "systemctl"
}

@test "other PostgreSQL pins, stale ones included, are left alone" {
    podman_host
    local pin before
    for pin in "$PG $PG.6" "docker.io/library/postgres:16 $PG_LATEST" "$CADDY $CADDY_NEW"; do
        rm -f "$(pins)"
        write_pins "$pin"
        before=$(snapshot)
        run lib 'drop_postgres_latest_pin; echo "$POSTGRES_PIN_DROPPED"'
        assert_success
        assert_output false
        assert_equal "$(snapshot)" "$before"
    done
    refute_called "daemon-reload"
}

@test "installing PostgreSQL deploys the repo's version over a :latest pin" {
    local rt
    for rt in podman docker; do
        use_runtime "$rt"
        stub systemctl
        write_pins "$PG $PG_LATEST"
        run lib 'stage_stack postgresql'
        assert_success
        assert_output_contains "Removed the saved pin"
    done
    assert_file_contains "$QUADLET_DIR/postgresql.container" "Image=$PG"
    assert_file_contains "$(compose_dir)/postgresql/compose.yaml" "image: $PG"
}

@test "repairing the pin restarts PostgreSQL on Podman" {
    latest_pinned podman_host
    run lib 'repair_postgres_pin'
    assert_success
    assert_output_contains "Restarting PostgreSQL"
    assert_called "systemctl --user restart postgresql.service"
    assert_called "systemctl --user restart pgadmin.service"
}

@test "repairing the pin recreates PostgreSQL's containers on Docker" {
    latest_pinned docker_host
    fake_runtime docker "" 'case "$*" in "container inspect"*) echo running ;; esac'
    run lib 'repair_postgres_pin'
    assert_success
    assert_called "compose -p postgresql"
    assert_called "up -d"
}

@test "without a :latest pin nothing is restarted" {
    podman_host
    run lib 'repair_postgres_pin; echo done'
    assert_success
    assert_output "done"
    refute_called "restart"
}

@test "removing the pin where PostgreSQL isn't installed restarts nothing" {
    use_runtime podman
    stub systemctl 'case "$*" in *LoadState*) echo not-found ;; *is-*) exit 1 ;; esac'
    write_pins "$PG $PG_LATEST"
    run lib 'repair_postgres_pin; echo done'
    assert_success
    assert_output_contains "Removed the saved pin"
    refute_called "restart"
}

@test "a PostgreSQL that won't restart is reported, and the script goes on" {
    latest_pinned podman_host
    stub systemctl 'case "$*" in *restart*) exit 1 ;; esac'
    run lib 'repair_postgres_pin; echo done'
    assert_success
    assert_output_contains "PostgreSQL didn't restart"
    assert_equal "${lines[-1]}" "done"
}
