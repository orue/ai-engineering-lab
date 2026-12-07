#!/usr/bin/env bash
# lib-s3.sh — Object storage behind one set of .env variables, served by the
# lab's Garage or by an external S3-compatible provider. Sourced by
# lib-ai-engineering-lab.sh. See docs/OBJECT-STORAGE.md.
#
#   S3_PROVIDER           garage (default) | external
#   S3_ENDPOINT           http(s)://host[:port], as containers reach it
#   S3_REGION
#   S3_URL_STYLE          path | vhost
#   S3_ACCESS_KEY_ID
#   S3_SECRET_ACCESS_KEY
#   S3_BUCKET_<NAME>      one per bucket in S3_BUCKET_NAMES
#
# With garage the installers write the endpoint, region, style and keys; with
# external they are the user's and are never written over.

S3_BUCKET_NAMES=(lakehouse mlflow langfuse)

s3_provider() {
    local p
    p=$(get_env_value S3_PROVIDER 2>/dev/null || true)
    echo "${p:-garage}"
}

# Is this stack provided from outside the lab? It then satisfies dependencies
# and is never installed.
stack_external() { [ "$1" = object-storage ] && [ "$(s3_provider)" = external ]; }

# The stacks provided from outside, comma-separated.
external_stacks() { stack_external object-storage && echo object-storage; return 0; }

# The configured bucket names, one per line. A bucket set to nothing is unused.
s3_buckets() {
    local name value
    for name in "${S3_BUCKET_NAMES[@]}"; do
        value=$(get_env_value "S3_BUCKET_${name^^}" 2>/dev/null || true)
        [ -z "$value" ] || echo "$value"
    done
}

_s3_write() { _write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" "$1" "$1=$2"; }

# Fill in .env before a stack that uses object storage is installed.
s3_sync_settings() {
    local provider name key access secret
    provider=$(s3_provider)
    case "$provider" in
        garage | external) ;;
        *) ui_error "S3_PROVIDER=$provider in .env: use 'garage' or 'external'."; return 1 ;;
    esac
    ensure_env_value S3_PROVIDER "$provider" || return 1
    # Only a missing line gets a default: an empty one means "no such bucket".
    for name in "${S3_BUCKET_NAMES[@]}"; do
        key="S3_BUCKET_${name^^}"
        grep -q "^$key=" "$AI_ENGINEERING_LAB_ENV_FILE" 2>/dev/null \
            || ensure_env_value "$key" "$name" || return 1
    done

    if [ "$provider" = external ]; then
        ensure_env_value S3_REGION us-east-1 && ensure_env_value S3_URL_STYLE path
        return
    fi

    _s3_write S3_ENDPOINT "http://$(lab_endpoint object-storage ailab-garage 3900 3900)" || return 1
    _s3_write S3_REGION garage || return 1
    _s3_write S3_URL_STYLE path || return 1
    # Garage's key is generated where Garage runs. On another server it has to
    # be copied over by hand.
    access=$(get_env_value GARAGE_S3_ACCESS_KEY 2>/dev/null || true)
    secret=$(get_env_value GARAGE_S3_SECRET_KEY 2>/dev/null || true)
    if is_local_stack object-storage && [ -n "$access" ] && [ -n "$secret" ]; then
        _s3_write S3_ACCESS_KEY_ID "$access" || return 1
        _s3_write S3_SECRET_ACCESS_KEY "$secret" || return 1
    fi
}

# Whether the external provider's settings can be used. Says what is wrong.
s3_check_settings() {
    local key value bad=0 bucket
    for key in S3_ENDPOINT S3_REGION S3_URL_STYLE S3_ACCESS_KEY_ID S3_SECRET_ACCESS_KEY S3_BUCKET_LAKEHOUSE; do
        env_has "$key" || { ui_error "$key is not set in .env"; bad=1; }
    done
    [ "$bad" = 0 ] || return 1
    value=$(get_env_value S3_ENDPOINT)
    if ! [[ "$value" =~ ^https?://[A-Za-z0-9._-]+(:[0-9]+)?/?$ ]]; then
        ui_error "S3_ENDPOINT=$value: use http(s)://host or http(s)://host:port, without a bucket or path."
        bad=1
    fi
    value=$(get_env_value S3_URL_STYLE)
    case "$value" in
        path | vhost) ;;
        *) ui_error "S3_URL_STYLE=$value: use 'path' or 'vhost'."; bad=1 ;;
    esac
    while read -r bucket; do
        [[ "$bucket" =~ ^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$ ]] \
            || { ui_error "'$bucket' isn't a valid bucket name."; bad=1; }
    done < <(s3_buckets)
    return "$bad"
}

# rclone against the configured storage. Uses the caller's envfile and net.
_s3_rclone() {
    engine run --rm -i --env-file "$envfile" "${net[@]}" "$RCLONE_IMAGE" "$@"
}

# Check an external provider with the configured key: list buckets, create the
# missing ones, then write and delete a test object in each. Fails when a
# bucket is missing or unusable, naming it. Runs in a subshell, so the file
# holding the key is always removed.
s3_verify() (
    local envfile endpoint host err bucket object
    local -a net=(--add-host=host.containers.internal:host-gateway) buckets=() missing=() unwritable=()
    s3_check_settings || exit 1
    endpoint=$(get_env_value S3_ENDPOINT)

    envfile=$(mktemp) || exit 1
    err=$(mktemp) || exit 1
    trap 'rm -f "$envfile" "$err"' EXIT
    # In a file, not on the command line, where other users could read it.
    {
        echo "RCLONE_CONFIG_LAB_TYPE=s3"
        echo "RCLONE_CONFIG_LAB_PROVIDER=Other"
        echo "RCLONE_CONFIG_LAB_ENDPOINT=${endpoint%/}"
        echo "RCLONE_CONFIG_LAB_REGION=$(get_env_value S3_REGION)"
        echo "RCLONE_CONFIG_LAB_ACCESS_KEY_ID=$(get_env_value S3_ACCESS_KEY_ID)"
        echo "RCLONE_CONFIG_LAB_SECRET_ACCESS_KEY=$(get_env_value S3_SECRET_ACCESS_KEY)"
        echo "RCLONE_CONFIG_LAB_FORCE_PATH_STYLE=$([ "$(get_env_value S3_URL_STYLE)" = path ] && echo true || echo false)"
        echo "RCLONE_RETRIES=1"
        echo "RCLONE_LOW_LEVEL_RETRIES=2"
        echo "RCLONE_CONTIMEOUT=10s"
        echo "RCLONE_TIMEOUT=30s"
    } > "$envfile"
    # A name without a dot is a container on the shared network.
    host=${endpoint#*://}
    host=${host%%[:/]*}
    if [[ "$host" != *.* ]] && engine network inspect "$AI_ENGINEERING_LAB_NETWORK" &>/dev/null; then
        net+=(--network "$AI_ENGINEERING_LAB_NETWORK")
    fi

    if ! engine image inspect "$RCLONE_IMAGE" &>/dev/null && ! engine pull "$RCLONE_IMAGE" >/dev/null; then
        ui_error "Couldn't pull $RCLONE_IMAGE, which checks the storage."
        exit 1
    fi

    echo "Checking object storage at $endpoint..."
    if _s3_rclone lsd lab: </dev/null >/dev/null 2>"$err"; then
        ui_success "Listed the buckets"
    else
        ui_warning "This key can't list all buckets (usual for a bucket-scoped key): checking each one."
    fi

    mapfile -t buckets < <(s3_buckets)
    for bucket in "${buckets[@]}"; do
        if ! _s3_rclone lsf "lab:$bucket" --max-depth 1 </dev/null >/dev/null 2>"$err"; then
            if _s3_rclone mkdir "lab:$bucket" </dev/null >/dev/null 2>&1 \
                && _s3_rclone lsf "lab:$bucket" --max-depth 1 </dev/null >/dev/null 2>"$err"; then
                ui_success "Created bucket $bucket"
            else
                missing+=("$bucket")
                continue
            fi
        fi
        object="lab:$bucket/ailab-access-test-$(random_secret 8)"
        if echo ok | _s3_rclone rcat --s3-no-check-bucket "$object" >/dev/null 2>"$err" \
            && _s3_rclone deletefile --s3-no-check-bucket "$object" </dev/null >/dev/null 2>"$err"; then
            ui_success "Bucket $bucket: wrote and deleted a test object"
        else
            unwritable+=("$bucket")
        fi
    done

    [ ${#missing[@]} -gt 0 ] || [ ${#unwritable[@]} -gt 0 ] || exit 0
    echo
    if [ ${#missing[@]} -gt 0 ]; then
        ui_error "Create these buckets at your provider, give the key read and write access, and run this again:"
        printf '      %s\n' "${missing[@]}"
        echo "    A name may be taken by someone else: change it with S3_BUCKET_<NAME> in .env."
    fi
    [ ${#unwritable[@]} -eq 0 ] || ui_error "The key can't write and delete objects in: ${unwritable[*]}"
    echo "    Last error: $(tail -1 "$err")"
    echo "    If every bucket fails, check S3_ENDPOINT, S3_REGION, S3_URL_STYLE and the key."
    exit 1
)
