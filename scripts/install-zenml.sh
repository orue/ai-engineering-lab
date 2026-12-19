#!/usr/bin/env bash
# install-zenml.sh — Install the ZenML stack, ML pipelines with artifacts in object storage.
set -euo pipefail
# cspell:words zenml

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "zenml"

ui_header "ZenML Installer"

check_install_prereqs zenml

case "$(uname -m)" in
    x86_64 | amd64) ;;
    *)
        ui_error "ZenML's server image is published for x86_64 (amd64) only; this server is $(uname -m)."
        exit 1 ;;
esac

# Artifacts go in their own bucket. The lab's list of buckets (lib-s3.sh) only
# knows the built-in ones, so this run adds zenml to it: S3_BUCKET_ZENML goes
# in .env, and an external provider's check covers it.
S3_BUCKET_NAMES+=(zenml)
s3_sync_settings || exit 1
if stack_external object-storage; then
    s3_verify || exit 1
elif ! env_has S3_SECRET_ACCESS_KEY; then
    ui_error "Object storage isn't set up (no S3 keys in .env). Install it first, then run this again."
    exit 1
fi
BUCKET=$(get_env_value S3_BUCKET_ZENML 2>/dev/null || true)
if [ -z "$BUCKET" ]; then
    ui_error "S3_BUCKET_ZENML is empty in .env, so ZenML has nowhere to keep artifacts."
    echo "  Set it to a bucket name (zenml), then run this again."
    exit 1
fi

# The lab's Garage: create the bucket and let the lab's key use it, the way
# install-object-storage.sh does for its buckets. The key can't create buckets
# over S3.
if ! stack_external object-storage; then
    if is_local_stack object-storage && [ "$(service_state ailab-garage.service)" = running ]; then
        garage() { engine exec ailab-garage /garage "$@"; }
        if ! garage bucket info "$BUCKET" >/dev/null 2>&1; then
            echo "Creating bucket $BUCKET in Garage..."
            garage bucket create "$BUCKET" >/dev/null || { ui_error "Couldn't create bucket $BUCKET in Garage."; exit 1; }
        fi
        garage bucket allow --read --write --owner "$BUCKET" --key "$(get_env_value S3_ACCESS_KEY_ID)" >/dev/null \
            || { ui_error "Couldn't give the lab's S3 key access to bucket $BUCKET."; exit 1; }
    elif is_local_stack object-storage; then
        ui_error "Garage isn't running. Start it (or install object storage), then run this again."
        exit 1
    else
        ui_warning "Garage runs on another server: if the '$BUCKET' bucket isn't there yet, create it there"
        echo "  (docker instead of podman under Docker):"
        echo "    podman exec ailab-garage /garage bucket create $BUCKET"
        echo "    podman exec ailab-garage /garage bucket allow --read --write --owner $BUCKET --key <S3_ACCESS_KEY_ID>"
    fi
fi

# The admin password and the secrets key are used when the database is first
# made. The key encrypts ZenML's secrets from then on: a new one can't read
# them, so it is never replaced once the volume exists.
ensure_env_value ZENML_ADMIN_USER admin
ensure_real_secret ZENML_ADMIN_PASSWORD ailab-zenml-data || exit 1
if ! env_has ZENML_SECRETS_KEY; then
    if [ "${AI_ENGINEERING_LAB_IN_SWITCH:-}" = 1 ] || engine volume inspect ailab-zenml-data &>/dev/null; then
        ui_error "ZENML_SECRETS_KEY is missing from .env, but ZenML's data is there."
        echo "  Put the old key back (from a backup of .env), or ZenML can't read its secrets."
        echo "  Starting over instead: remove the stack with its data, then run this again."
        exit 1
    fi
    ensure_env_secret ZENML_SECRETS_KEY 32
fi
ensure_env_secret ZENML_JWT_SECRET 32

was_installed=false
is_stack_installed zenml && was_installed=true

echo "Staging stack files..."
stage_stack "zenml"
# Also writes zenml.env from .env.
copy_stack_config_files "zenml"

ensure_stack_volumes "zenml"
echo "Starting ZenML..."
start_stack "zenml"
[ "$was_installed" = false ] || apply_stack "zenml"

echo "Waiting for ZenML (the first start sets up its database)..."
wait_for_container ailab-zenml 240 \
    || ui_warning "ZenML isn't healthy yet. Check: $(is_docker && echo 'docker logs ailab-zenml' || echo 'journalctl --user -u ailab-zenml.service')"

echo
ui_success "ZenML installed"
echo "  ZenML:     http://localhost:8237"
echo "  Login:     $(get_env_value ZENML_ADMIN_USER), password ZENML_ADMIN_PASSWORD in .env"
echo "  From JupyterLab: zenml login http://$(lab_endpoint zenml ailab-zenml 8080 8237)"
echo "  Artifacts: register bucket $BUCKET as the artifact store (see docs/stacks/zenml.md)."
echo
print_status_hint "zenml"
refresh_dashboard_status
