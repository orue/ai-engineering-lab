#!/usr/bin/env bash
# install-mlflow.sh — Install the MLflow stack, tracking server and model registry.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "mlflow"

ui_header "MLflow Installer"

check_install_prereqs mlflow

# MLflow keeps runs and registered models in PostgreSQL and artifacts in
# object storage, so both have to be there.
if [ "$(service_state ailab-postgres.service)" != "running" ]; then
    if is_local_stack postgres; then
        ui_error "PostgreSQL isn't running. Install it first (menu: Install a stack → PostgreSQL), then run this again."
        exit 1
    fi
    ui_warning "PostgreSQL runs on another server: create the 'mlflow' database and role there yourself,"
    echo "  using MLFLOW_DB_PASSWORD from .env."
fi
s3_sync_settings || exit 1
if stack_external object-storage; then
    s3_verify || exit 1
elif ! env_has S3_SECRET_ACCESS_KEY; then
    ui_error "Object storage isn't set up (no S3 keys in .env). Install it first, then run this again."
    exit 1
fi
if [ -z "$(get_env_value S3_BUCKET_MLFLOW 2>/dev/null || true)" ]; then
    ui_error "S3_BUCKET_MLFLOW is empty in .env, so MLflow has nowhere to keep artifacts."
    echo "  Set it to a bucket name (the lab's Garage makes 'mlflow'), then run this again."
    exit 1
fi

ensure_env_secret MLFLOW_DB_PASSWORD 24

if [ "$(service_state ailab-postgres.service)" = "running" ]; then
    echo "Preparing the MLflow database..."
    ensure_pg_database mlflow MLFLOW_DB_PASSWORD || exit 1
fi

was_installed=false
is_stack_installed mlflow && was_installed=true

echo "Staging stack files..."
stage_stack "mlflow"
# Also writes mlflow.env from .env.
copy_stack_config_files "mlflow"

# The image is built here, from images/mlflow/. Rebuilt on every run so a
# changed Dockerfile or lock file takes effect; unchanged layers are cached.
build_stack_image "mlflow" || { ui_error "Couldn't build the MLflow image."; exit 1; }

ensure_stack_volumes "mlflow"
echo "Starting MLflow..."
start_stack "mlflow"
[ "$was_installed" = false ] || apply_stack "mlflow"

echo "Waiting for MLflow (the first start sets up its database)..."
wait_for_container ailab-mlflow 180 \
    || ui_warning "MLflow isn't healthy yet. Check: $(is_docker && echo 'docker logs ailab-mlflow' || echo 'journalctl --user -u ailab-mlflow.service')"

echo
ui_success "MLflow installed"
echo "  MLflow:    http://localhost:5000  (no login: anyone who can reach the port can read and change runs)"
echo "  From JupyterLab: mlflow.set_tracking_uri(\"http://$(lab_endpoint mlflow ailab-mlflow 5000 5000)\")"
echo "  Artifacts: bucket $(get_env_value S3_BUCKET_MLFLOW), sent through MLflow, so clients need no S3 key."
echo "  Opening it by a name that isn't this server's (a DNS name, a VPN address)? Add it to"
echo "  MLFLOW_ALLOWED_HOSTS in .env and run this again."
echo
print_status_hint "mlflow"
refresh_dashboard_status
