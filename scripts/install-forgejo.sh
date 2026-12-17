#!/usr/bin/env bash
set -euo pipefail
# cspell:words forgejo

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "forgejo"

ui_header "Forgejo (Git server + Actions) Installer"

check_install_prereqs forgejo

# Forgejo keeps users, issues and pull requests in PostgreSQL.
if [ "$(service_state ailab-postgres.service)" != "running" ]; then
    if is_local_stack postgres; then
        ui_error "PostgreSQL isn't running. Install it first (menu: Install a stack → PostgreSQL), then run this again."
        exit 1
    fi
    ui_warning "PostgreSQL runs on another server: create the 'forgejo' database and role there yourself,"
    echo "  using FORGEJO_DB_PASSWORD from .env."
fi

ensure_env_secret FORGEJO_DB_PASSWORD 24
env_has FORGEJO_ADMIN_USER || ensure_env_value FORGEJO_ADMIN_USER "ailab"
# Forgejo stores the admin password when the account is made, on the first
# install; changing .env later changes nothing.
ensure_real_secret FORGEJO_ADMIN_PASSWORD ailab-forgejo-data
# Clone URLs, links and what CI jobs clone from. localhost only works on the
# server itself, so default to the server's address.
if ! env_has FORGEJO_URL; then
    addr=$(probe_host)
    [ "$addr" != localhost ] || addr=$(hostname -I 2>/dev/null | awk '{print $1}')
    ensure_env_value FORGEJO_URL "http://${addr:-localhost}:3003"
fi

if [ "$(service_state ailab-postgres.service)" = "running" ]; then
    echo "Preparing the Forgejo database..."
    ensure_pg_database forgejo FORGEJO_DB_PASSWORD || exit 1
fi

was_installed=false
is_stack_installed forgejo && was_installed=true

echo "Staging stack files..."
stage_stack "forgejo"
# Also writes forgejo.env from .env.
copy_stack_config_files "forgejo"

# Forgejo runs as git (uid 1000) and writes app.ini and the repositories
# into the volume.
ensure_stack_volumes "forgejo"
engine run --rm --user root -v ailab-forgejo-data:/v:Z "$HELPER_IMAGE" chown 1000:1000 /v

echo "Starting Forgejo..."
start_stack "forgejo"
[ "$was_installed" = false ] || apply_stack "forgejo"

echo "Waiting for Forgejo (the first start sets up the database; this can take a minute)..."
if ! wait_for_container ailab-forgejo 300; then
    ui_error "Forgejo isn't healthy. Check: $(is_docker && echo 'docker logs ailab-forgejo' || echo 'journalctl --user -u ailab-forgejo.service')"
    exit 1
fi

# The admin account, made once. Registration is off, so this is how anyone
# gets in. The password goes in on stdin, so it isn't on the host's command
# lines (and survives sudo, which drops the environment).
admin=$(get_env_value FORGEJO_ADMIN_USER)
admins=$(engine exec ailab-forgejo forgejo admin user list --admin | awk 'NR > 1 {print $2}') || {
    ui_error "Couldn't list Forgejo's admin accounts. Check: $(is_docker && echo 'docker logs ailab-forgejo' || echo 'journalctl --user -u ailab-forgejo.service')"
    exit 1
}
if grep -qxF "$admin" <<< "$admins"; then
    echo "  Admin account '$admin' is already there."
else
    echo "Making the admin account '$admin'..."
    # shellcheck disable=SC2016  # expanded by the container's sh
    get_env_value FORGEJO_ADMIN_PASSWORD | engine exec -i ailab-forgejo sh -c \
        'read -r p; forgejo admin user create --admin --username "$1" --email "$1@localhost" --password "$p" --must-change-password=false' \
        sh "$admin" >/dev/null
fi

echo
ui_success "Forgejo installed"
echo "  Forgejo:   $(get_env_value FORGEJO_URL)"
echo "  Log in:    $admin, with FORGEJO_ADMIN_PASSWORD from .env. Sign-up is off: add users as the admin."
echo "  Git SSH:   port 2222 (add your key under Settings → SSH / GPG keys)"
echo "  If the URL above isn't how you reach the server, set FORGEJO_URL in .env and run this again."
echo
print_status_hint "forgejo"
refresh_dashboard_status
