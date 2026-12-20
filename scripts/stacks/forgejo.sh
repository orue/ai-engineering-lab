# shellcheck shell=bash
# forgejo: a Git server with Actions, its data in the lab's PostgreSQL.
# Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034
# cspell:words forgejo healthz PASSWD bookworm

# Catalog
STACK_STATUS["forgejo"]=available
STACK_NAMES["forgejo"]="Forgejo + runner"
STACK_RAM_MB["forgejo"]=2000
STACK_PHASE["forgejo"]="6-mlops"
STACK_DEPENDS["forgejo"]="postgres"
STACK_ROLE["forgejo"]=platform
STACK_SKILLS["forgejo"]="git,ci-cd"
STACK_CLOUD_EQUIV["forgejo"]="GitHub + Actions"
STACK_DOCS_URL["forgejo"]="https://forgejo.org/docs/latest/"
STACK_SUMMARY["forgejo"]="A Git server with CI runners."
STACK_WEB_UI["forgejo"]="ailab-forgejo.service"

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["forgejo"]=1024
STACK_MIN_CPU["forgejo"]=2
STACK_DISK_GB["forgejo"]=10
STACK_ARCH["forgejo"]=both
STACK_GPU["forgejo"]=none

# Install
STACK_DESCRIPTIONS["forgejo"]="Git server with Actions (CI)"
STACK_SERVICES["forgejo"]="ailab-forgejo.service"
STACK_QUADLETS["forgejo"]="ailab-forgejo.container,ailab-forgejo-runner.container,ailab-forgejo-data.volume,ailab-forgejo.network"
# The Actions runner runs only where the engine is rootless (see
# forgejo_runner_supported). It isn't in STACK_SERVICES: under Docker it's in
# compose.runner.yaml, listed in .compose-files only when it's deployed.
STACK_OPTIONAL_CONTAINERS["forgejo"]="ailab-forgejo-runner"
STACK_VOLUMES["forgejo"]="ailab-forgejo-data"
# Networks the stack owns (its compose files' non-external "name:" values; never ailab-net).
STACK_NETWORKS["forgejo"]="ailab-forgejo"
STACK_IMAGES["forgejo"]="data.forgejo.org/forgejo/forgejo:17.0.3-rootless"
STACK_SCRIPTS["forgejo"]="install-forgejo.sh"
STACK_CONFIG_FILES["forgejo"]="forgejo.env,forgejo-runner.yaml"
# 3003 is the web UI and HTTP Git, 2222 Git over SSH.
SERVICE_INFO["ailab-forgejo.service"]="Forgejo:3003:http"
SERVICE_UFW_PORTS["ailab-forgejo.service"]="3003,2222/tcp"

# Forgejo keeps repositories' metadata, users and issues in PostgreSQL.
CROSS_CALLS+=("forgejo postgres 5432")

# The runner hands the engine's socket to nothing but itself, so it is only as
# powerful as the user who owns that socket. Rootless Podman and rootless Docker:
# the lab user. Rootful Docker: root, so there is no runner there.
forgejo_runner_supported() {
    ! is_docker || [ "$(recorded_docker_mode)" = rootless ]
}

# The runner's UUID for an offline-registration secret: Forgejo takes the
# secret's first 16 characters as bytes and shows them as a UUID.
forgejo_runner_uuid() {
    local h
    h=$(printf '%s' "${1:0:16}" | od -An -tx1 | tr -d ' \n')
    echo "${h:0:8}-${h:8:4}-${h:12:4}-${h:16:4}-${h:20:12}"
}

# Job image for the runner's labels. Pinned; Node is there for JavaScript
# actions such as actions/checkout.
FORGEJO_JOB_IMAGE="data.forgejo.org/oci/node:22-bookworm"

# forgejo.env, in <dir>: Forgejo's settings, made from .env on every install
# and update (the shipped file is an empty template). Forgejo copies them into
# app.ini in its volume at each start. Edit .env, not this file.
write_forgejo_env() {
    local f="$1/forgejo.env" g=get_env_value pg url host
    env_has FORGEJO_DB_PASSWORD || { : > "$f"; return 0; }  # not set up yet: install-forgejo.sh does it
    load_config 2>/dev/null || true
    pg=$(lab_endpoint postgres ailab-postgres 5432 5432)
    url=$($g FORGEJO_URL 2>/dev/null || echo http://localhost:3003)
    url=${url%/}
    host=${url#*://}
    host=${host%%[:/]*}
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        echo "FORGEJO__database__DB_TYPE=postgres"
        echo "FORGEJO__database__HOST=$pg"
        echo "FORGEJO__database__NAME=forgejo"
        echo "FORGEJO__database__USER=forgejo"
        echo "FORGEJO__database__PASSWD=$($g FORGEJO_DB_PASSWORD)"
        # Configured here, so the web installer never shows.
        echo "FORGEJO__security__INSTALL_LOCK=true"
        echo "FORGEJO__server__ROOT_URL=$url/"
        echo "FORGEJO__server__DOMAIN=$host"
        echo "FORGEJO__server__SSH_DOMAIN=$host"
        # Forgejo's own SSH server, on the same port inside and out, so clone
        # URLs show the right one.
        echo "FORGEJO__server__START_SSH_SERVER=true"
        echo "FORGEJO__server__SSH_PORT=2222"
        echo "FORGEJO__server__SSH_LISTEN_PORT=2222"
        # The installer makes the admin account; the admin adds the others.
        # Workflows run code on this server, so no one signs up on their own.
        echo "FORGEJO__service__DISABLE_REGISTRATION=true"
        echo "FORGEJO__actions__ENABLED=true"
        echo "FORGEJO__log__LEVEL=Info"
    } > "$f.new"
    chmod 600 "$f.new"
    mv -f "$f.new" "$f"
    _write_forgejo_runner_config "$1"
}

# forgejo-runner.yaml, in <dir>: the runner's settings and its connection,
# from FORGEJO_RUNNER_SECRET in .env. Empty where there is no runner.
_write_forgejo_runner_config() {
    local f="$1/forgejo-runner.yaml" secret
    secret=$(get_env_value FORGEJO_RUNNER_SECRET 2>/dev/null || true)
    if [ -z "$secret" ] || ! forgejo_runner_supported; then : > "$f"; return 0; fi
    cat > "$f.new" <<EOF
# Written by ai-engineering-lab from .env; edit .env, not this file.
log:
  level: info
  job_level: info
runner:
  capacity: 1
  timeout: 3h
  labels:
    - "docker:docker://$FORGEJO_JOB_IMAGE"
    - "ubuntu-latest:docker://$FORGEJO_JOB_IMAGE"
cache:
  enabled: true
container:
  # Jobs reach Forgejo and the runner's cache here, and nothing else of the lab.
  network: ailab-forgejo
  # What keeps jobs inside their containers: never the engine's socket,
  # never privileged, no host paths or volumes mounted.
  docker_host: "-"
  privileged: false
  valid_volumes: []
  options: "--memory=2g"
server:
  connections:
    ailab:
      url: http://ailab-forgejo:3000/
      uuid: $(forgejo_runner_uuid "$secret")
      token: $secret
EOF
    chmod 600 "$f.new"
    mv -f "$f.new" "$f"
}
