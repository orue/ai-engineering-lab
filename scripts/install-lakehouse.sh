#!/usr/bin/env bash
# install-lakehouse.sh — Install the lakehouse stack (Lakekeeper catalog and Trino); needs PostgreSQL and object storage.
set -euo pipefail
# cspell:words lakekeeper trino

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "lakehouse"

ui_header "Lakehouse Installer"

check_install_prereqs lakehouse

# Lakekeeper keeps the catalog in PostgreSQL, and the tables go in object
# storage, so both have to be there.
if [ "$(service_state ailab-postgres.service)" != "running" ]; then
    if is_local_stack postgres; then
        ui_error "PostgreSQL isn't running. Install it first (menu: Install a stack → PostgreSQL), then run this again."
        exit 1
    fi
    ui_warning "PostgreSQL runs on another server: create the 'lakekeeper' database and role there yourself,"
    echo "  using LAKEKEEPER_DB_PASSWORD from .env."
fi
s3_sync_settings || exit 1
if stack_external object-storage; then
    s3_verify || exit 1
elif ! env_has S3_SECRET_ACCESS_KEY; then
    ui_error "Object storage isn't set up (no S3 keys in .env). Install it first, then run this again."
    exit 1
fi
bucket=$(get_env_value S3_BUCKET_LAKEHOUSE 2>/dev/null || true)
if [ -z "$bucket" ]; then
    ui_error "S3_BUCKET_LAKEHOUSE is empty in .env, so the tables have nowhere to go."
    echo "  Set it to a bucket name (the lab's Garage makes 'lakehouse'), then run this again."
    exit 1
fi

ensure_env_secret LAKEKEEPER_DB_PASSWORD 24
# Lakekeeper encrypts the warehouse's S3 key in its database with this. If it
# is lost, running this installer again stores the key anew.
ensure_env_secret LAKEKEEPER_ENCRYPTION_KEY 32

if [ "$(service_state ailab-postgres.service)" = "running" ]; then
    echo "Preparing the Lakekeeper database..."
    ensure_pg_database lakekeeper LAKEKEEPER_DB_PASSWORD || exit 1
fi

was_installed=false
is_stack_installed lakehouse && was_installed=true

echo "Staging stack files..."
stage_stack "lakehouse"
# Under Docker, Lakekeeper's migration is an extra compose file, so it runs
# before Lakekeeper on every `up`.
if is_docker; then
    printf '%s\n' compose.yaml compose.migrate.yaml > "$COMPOSE_DEPLOY_DIR/lakehouse/.compose-files"
fi
# Also writes lakekeeper.env and lakehouse-s3.env from .env.
copy_stack_config_files "lakehouse"

# Trino runs as uid 1000 and writes its working files into the volume.
ensure_stack_volumes "lakehouse"
engine run --rm --user root -v ailab-trino-data:/v:Z "$HELPER_IMAGE" chown 1000:1000 /v

# Spark's Iceberg jars, into their volume: downloaded once, kept when their
# checksum still matches, and the ones no longer listed removed. A checksum
# that doesn't match stops the install.
echo "Fetching Spark's Iceberg jars (about 120 MB the first time)..."
jar_list=""
for entry in "${LAKEHOUSE_SPARK_JARS[@]}"; do jar_list+="$entry"$'\n'; done
# shellcheck disable=SC2016  # the script runs in the helper container
if ! printf '%s' "$jar_list" | engine run --rm -i --user root -v ailab-spark-jars:/jars:Z "$HELPER_IMAGE" sh -euc '
    keep=""
    while read -r path sum; do
        [ -n "$path" ] || continue
        name=${path##*/}
        keep="$keep $name"
        if [ -f "/jars/$name" ] && echo "$sum  /jars/$name" | sha256sum -c -s; then continue; fi
        wget -q -O "/jars/$name.part" "https://repo1.maven.org/maven2/$path"
        if ! echo "$sum  /jars/$name.part" | sha256sum -c -s; then
            rm -f "/jars/$name.part"
            echo "$name: checksum mismatch" >&2
            exit 1
        fi
        mv "/jars/$name.part" "/jars/$name"
    done
    for f in /jars/*; do
        case " $keep " in *" ${f##*/} "*) ;; *) rm -f "$f" ;; esac
    done
    chmod 644 /jars/*'; then
    ui_error "Couldn't fetch Spark's Iceberg jars from Maven Central."
    exit 1
fi

echo "Starting Lakekeeper, Trino and Spark..."
start_stack "lakehouse"
[ "$was_installed" = false ] || apply_stack "lakehouse"

echo "Waiting for Lakekeeper..."
if ! wait_for_container ailab-lakekeeper 180; then
    ui_error "Lakekeeper didn't start. Check: $(is_docker && echo 'docker logs ailab-lakekeeper-migrate; docker logs ailab-lakekeeper' \
        || echo 'journalctl --user -u ailab-lakekeeper-migrate.service -u ailab-lakekeeper.service')"
    exit 1
fi

# ── The warehouse: where Lakekeeper keeps the tables, and with which key ──

api="http://$(probe_host):8181/management/v1"

# A JSON string, quoted.
json_quote() {
    local s="$1"
    s=${s//\\/\\\\}
    s=${s//\"/\\\"}
    printf '"%s"' "$s"
}

# The storage settings, from .env. Lakekeeper reaches object storage at
# S3_ENDPOINT, like the other containers. The key stays the lab's own: Garage
# can't hand out short-lived keys, so Lakekeeper doesn't vend any.
storage_json() {
    local endpoint style
    endpoint=$(get_env_value S3_ENDPOINT)
    style=$(get_env_value S3_URL_STYLE 2>/dev/null || true)
    printf '"storage-profile":{"type":"s3","bucket":%s,"key-prefix":%s,"region":%s,"endpoint":%s,' \
        "$(json_quote "$bucket")" "$(json_quote "$LAKEHOUSE_KEY_PREFIX")" \
        "$(json_quote "$(get_env_value S3_REGION)")" "$(json_quote "${endpoint%/}")"
    printf '"path-style-access":%s,"flavor":"s3-compat","sts-enabled":false,"remote-signing-enabled":false},' \
        "$([ "$style" = vhost ] && echo false || echo true)"
    printf '"storage-credential":{"type":"s3","credential-type":"access-key","aws-access-key-id":%s,"aws-secret-access-key":%s}' \
        "$(json_quote "$(get_env_value S3_ACCESS_KEY_ID)")" "$(json_quote "$(get_env_value S3_SECRET_ACCESS_KEY)")"
}

# POST <path> with JSON on stdin (never on the command line, where other
# users could read the key). Prints the response; fails on an HTTP error.
api_post() {
    local out code
    out=$(curl -sS -X POST "$api/$1" -H 'Content-Type: application/json' --data-binary @- -w '\n%{http_code}') || return 1
    code=${out##*$'\n'}
    printf '%s\n' "${out%$'\n'*}"
    [[ "$code" == 2* ]]
}

if ! command -v curl >/dev/null; then
    ui_error "curl isn't installed; it sets up Lakekeeper's warehouse. sudo apt-get install curl, then run this again."
    exit 1
fi

# The first start leaves the catalog open for bootstrap: with no login, this
# only accepts Lakekeeper's terms of use (Apache 2.0).
info=$(curl -fsS "$api/info") || { ui_error "Lakekeeper doesn't answer at $api."; exit 1; }
if grep -q '"bootstrapped":false' <<< "$info"; then
    echo "Bootstrapping Lakekeeper..."
    echo '{"accept-terms-of-use":true}' | api_post bootstrap >/dev/null \
        || { ui_error "Couldn't bootstrap Lakekeeper."; exit 1; }
fi

warehouse_id=$(curl -fsS "$api/warehouse" | tr ',' '\n' \
    | awk -v n="\"name\":\"$LAKEHOUSE_WAREHOUSE\"" '/"id":/ { id = $0 } $0 == n { print id; exit }' \
    | sed 's/.*"id":"\([^"]*\)".*/\1/') || true

# Lakekeeper writes and deletes a test file with the key before it saves
# anything, so a bad key or a missing bucket is caught here.
if [ -n "$warehouse_id" ]; then
    echo "Updating the '$LAKEHOUSE_WAREHOUSE' warehouse's storage settings and key..."
    if ! out=$(echo "{$(storage_json)}" | api_post "warehouse/$warehouse_id/storage"); then
        ui_error "Lakekeeper refused the storage settings: $out"
        exit 1
    fi
else
    echo "Creating the '$LAKEHOUSE_WAREHOUSE' warehouse in bucket $bucket..."
    if ! out=$(echo "{\"warehouse-name\":$(json_quote "$LAKEHOUSE_WAREHOUSE"),$(storage_json),\"delete-profile\":{\"type\":\"hard\"}}" \
        | api_post warehouse); then
        ui_error "Lakekeeper couldn't create the warehouse: $out"
        exit 1
    fi
fi

echo "Waiting for Trino (a minute on the first start)..."
wait_for_container ailab-trino 240 \
    || ui_warning "Trino isn't healthy yet. Check: $(is_docker && echo 'docker logs ailab-trino' || echo 'journalctl --user -u ailab-trino.service')"

echo "Waiting for Spark..."
wait_for_container ailab-spark 180 \
    || ui_warning "Spark isn't healthy yet. Check: $(is_docker && echo 'docker logs ailab-spark' || echo 'journalctl --user -u ailab-spark.service')"

host=$(probe_host)
echo
ui_success "Lakehouse installed"
echo "  Lakekeeper:  http://$host:8181/ui  (the catalog; no login: anyone who can reach it can drop tables)"
echo "  Iceberg REST catalog: http://$(lab_endpoint lakehouse ailab-lakekeeper 8181 8181)/catalog, warehouse '$LAKEHOUSE_WAREHOUSE'"
echo "  Trino:       http://$host:8082  (catalog 'iceberg'; any user name, no password)"
echo "  Spark UI:    http://$host:8087  (Spark Connect: sc://ailab-spark:15002, from containers on ailab-net only)"
echo "  Tables in:   s3://$bucket/$LAKEHOUSE_KEY_PREFIX/"
echo "  From JupyterLab: docs/stacks/lakehouse.md"
echo
print_status_hint "lakehouse"
refresh_dashboard_status
