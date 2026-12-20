# shellcheck shell=bash
# n8n: workflow automation, with its data in the lab's PostgreSQL.
# Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034
# cspell:words postgresdb healthz

# Catalog
STACK_STATUS["n8n"]=available
STACK_NAMES["n8n"]="n8n"
STACK_RAM_MB["n8n"]=750
STACK_PHASE["n8n"]="2-pipelines"
STACK_DEPENDS["n8n"]="postgres"
STACK_ROLE["n8n"]=data
STACK_SKILLS["n8n"]="workflow-automation,integration"
STACK_CLOUD_EQUIV["n8n"]="Step Functions"
STACK_DOCS_URL["n8n"]="https://docs.n8n.io/"
STACK_SUMMARY["n8n"]="n8n for visual workflow automation."
STACK_WEB_UI["n8n"]="ailab-n8n.service"

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["n8n"]=512
STACK_MIN_CPU["n8n"]=1
STACK_DISK_GB["n8n"]=3
STACK_ARCH["n8n"]=both
STACK_GPU["n8n"]=none

# Install
STACK_DESCRIPTIONS["n8n"]="Visual workflows that connect apps, APIs and LLMs"
STACK_SERVICES["n8n"]="ailab-n8n.service"
STACK_QUADLETS["n8n"]="ailab-n8n.container,ailab-n8n-data.volume,ailab-n8n.network"
STACK_VOLUMES["n8n"]="ailab-n8n-data"
# Networks the stack owns (its compose files' non-external "name:" values; never ailab-net).
STACK_NETWORKS["n8n"]="ailab-n8n"
STACK_IMAGES["n8n"]="docker.io/n8nio/n8n:3.6.5"
STACK_SCRIPTS["n8n"]="install-n8n.sh"
STACK_CONFIG_FILES["n8n"]="n8n.env"
SERVICE_INFO["ailab-n8n.service"]="n8n:5678:http"
SERVICE_UFW_PORTS["ailab-n8n.service"]="5678/tcp"

# Ports needed when n8n and what it calls are on different servers.
CROSS_CALLS+=("n8n postgres 5432" "n8n llm 4000")

# n8n.env, in <dir>: what the container reads, made from .env on every install
# and update (the shipped file is an empty template). Edit .env, not this file.
write_n8n_env() {
    local f="$1/n8n.env" g=get_env_value pg url
    env_has N8N_ENCRYPTION_KEY || { : > "$f"; return 0; }  # not set up yet: install-n8n.sh does it
    load_config 2>/dev/null || true
    pg=$(lab_endpoint postgres ailab-postgres 5432 5432)
    url=$($g N8N_URL 2>/dev/null || echo http://localhost:5678)
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        echo "DB_TYPE=postgresdb"
        echo "DB_POSTGRESDB_HOST=${pg%:*}"
        echo "DB_POSTGRESDB_PORT=${pg##*:}"
        echo "DB_POSTGRESDB_DATABASE=n8n"
        echo "DB_POSTGRESDB_USER=n8n"
        echo "DB_POSTGRESDB_PASSWORD=$($g N8N_DB_PASSWORD)"
        # Encrypts the credentials stored in the database. Losing it makes
        # them unreadable.
        echo "N8N_ENCRYPTION_KEY=$($g N8N_ENCRYPTION_KEY)"
        echo "N8N_ENFORCE_SETTINGS_FILE_PERMISSIONS=true"
        echo "N8N_EDITOR_BASE_URL=$url"
        echo "N8N_WEBHOOK_URL=$url/"
        # The lab serves plain HTTP on the LAN, with no TLS in front. With
        # secure cookies on, a browser on another computer can't log in.
        echo "N8N_SECURE_COOKIE=false"
        echo "N8N_DIAGNOSTICS_ENABLED=false"
        echo "GENERIC_TIMEZONE=$($g N8N_TIMEZONE 2>/dev/null || echo UTC)"
        echo "TZ=$($g N8N_TIMEZONE 2>/dev/null || echo UTC)"
    } > "$f.new"
    chmod 600 "$f.new"
    mv -f "$f.new" "$f"
}
