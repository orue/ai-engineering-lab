# shellcheck shell=bash
# metabase: charts and dashboards. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034
# cspell:words DBNAME

# Catalog
STACK_STATUS["metabase"]=available
STACK_NAMES["metabase"]="Metabase"
STACK_RAM_MB["metabase"]=1500
STACK_PHASE["metabase"]="1-database"
STACK_DEPENDS["metabase"]="postgres"
STACK_ROLE["metabase"]=data
STACK_SKILLS["metabase"]="bi,dashboards,sql"
STACK_CLOUD_EQUIV["metabase"]="QuickSight"
STACK_DOCS_URL["metabase"]="https://www.metabase.com/docs/"
STACK_SUMMARY["metabase"]="Metabase for charts and dashboards over your data."
STACK_WEB_UI["metabase"]="ailab-metabase.service"

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["metabase"]=1024
STACK_MIN_CPU["metabase"]=1
STACK_DISK_GB["metabase"]=3
STACK_ARCH["metabase"]=both
STACK_GPU["metabase"]=none

# Install
STACK_DESCRIPTIONS["metabase"]="Charts and dashboards over your data"
STACK_SERVICES["metabase"]="ailab-metabase.service"
STACK_QUADLETS["metabase"]="ailab-metabase.container,ailab-metabase-plugins.volume,ailab-metabase.network"
STACK_VOLUMES["metabase"]="ailab-metabase-plugins"
# Networks the stack owns (its compose files' non-external "name:" values; never ailab-net).
STACK_NETWORKS["metabase"]="ailab-metabase"
STACK_IMAGES["metabase"]="docker.io/metabase/metabase:v0.66.1.1"
STACK_SCRIPTS["metabase"]="install-metabase.sh"
STACK_CONFIG_FILES["metabase"]="metabase.env"
SERVICE_INFO["ailab-metabase.service"]="Metabase:3002:http"
SERVICE_UFW_PORTS["ailab-metabase.service"]="3002/tcp"

# Metabase keeps its own settings, questions and dashboards in PostgreSQL.
CROSS_CALLS+=("metabase postgres 5432")

# metabase.env, in <dir>: the app database settings, made from .env on every
# install and update (the shipped file is an empty template). Read by the
# runtimes as an environment file, never sourced.
write_metabase_env() {
    local f="$1/metabase.env" g=get_env_value pg
    env_has METABASE_DB_PASSWORD || { : > "$f"; return 0; }  # not set up yet: install-metabase.sh does it
    load_config 2>/dev/null || true
    pg=$(lab_endpoint postgres ailab-postgres 5432 5432)
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        echo "MB_DB_TYPE=postgres"
        echo "MB_DB_HOST=${pg%:*}"
        echo "MB_DB_PORT=${pg##*:}"
        echo "MB_DB_DBNAME=metabase"
        echo "MB_DB_USER=metabase"
        echo "MB_DB_PASS=$($g METABASE_DB_PASSWORD)"
        # Encrypts the data source passwords Metabase stores.
        echo "MB_ENCRYPTION_SECRET_KEY=$($g METABASE_ENCRYPTION_KEY)"
        # Signs login sessions; changing it logs everyone out.
        echo "MB_SESSION_SECRET_KEY=$($g METABASE_SESSION_KEY)"
    } > "$f.new"
    chmod 600 "$f.new"
    mv -f "$f.new" "$f"
}
