#!/usr/bin/env bash
# install-forgejo.sh — Install the Forgejo stack, a Git server with CI runners.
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

# The runner's registration secret: 40 hex characters, the first 16 naming the
# runner. Registering again with the same secret updates that runner.
forgejo_runner_supported && ensure_env_secret FORGEJO_RUNNER_SECRET 20

if [ "$(service_state ailab-postgres.service)" = "running" ]; then
    echo "Preparing the Forgejo database..."
    ensure_pg_database forgejo FORGEJO_DB_PASSWORD || exit 1
fi

was_installed=false
is_stack_installed forgejo && was_installed=true

echo "Staging stack files..."
stage_stack "forgejo"
# Also writes forgejo.env and forgejo-runner.yaml from .env.
copy_stack_config_files "forgejo"
# Under Docker the runner is an extra compose file, used only where Docker is
# rootless. (Podman is always rootless: its quadlet is always there.)
if is_docker; then
    { echo "compose.yaml"; ! forgejo_runner_supported || echo "compose.runner.yaml"; } \
        > "$COMPOSE_DEPLOY_DIR/forgejo/.compose-files"
fi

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

# The Actions runner: registered through Forgejo's CLI with the secret from
# .env (on stdin, off the command lines), then (re)started so it connects.
runner=none
if forgejo_runner_supported; then
    echo "Registering the Actions runner..."
    # No trailing newline: Forgejo counts it as part of the 40 characters.
    if printf '%s' "$(get_env_value FORGEJO_RUNNER_SECRET)" | engine exec -i ailab-forgejo \
        forgejo forgejo-cli actions register --secret-stdin --name ailab-runner \
        --labels docker,ubuntu-latest >/dev/null; then
        if is_docker; then
            compose_cmd forgejo up -d --force-recreate ailab-forgejo-runner >/dev/null
        else
            systemctl --user restart ailab-forgejo-runner.service
        fi
        runner=ok
    else
        ui_warning "Couldn't register the runner. Run this installer again once Forgejo is up."
        runner=failed
    fi
fi

echo
ui_success "Forgejo installed"
echo "  Forgejo:   $(get_env_value FORGEJO_URL)"
echo "  Log in:    $admin, with FORGEJO_ADMIN_PASSWORD from .env. Sign-up is off: add users as the admin."
echo "  Git SSH:   port 2222 (add your key under Settings → SSH / GPG keys)"
echo "  If the URL above isn't how you reach the server, set FORGEJO_URL in .env and run this again."
case "$runner" in
    ok) echo "  Actions:   runner 'ailab-runner' registered (Site administration → Actions → Runners)." ;;
    none)
        ui_warning "No Actions runner: Docker runs as root here, and a runner would give CI jobs root on this server."
        echo "    The Git server works. For Actions, use rootless Docker or Podman:"
        echo "      switch to Podman:      ./scripts/switch-runtime.sh"
        echo "      or rootless Docker:    remove Docker (menu → Container runtime → Remove runtime),"
        echo "                             then ./scripts/setup-docker.sh --mode rootless"
        ;;
esac
echo
print_status_hint "forgejo"
refresh_dashboard_status
