# shellcheck shell=bash
# zenml: a ZenML server for ML pipelines, keeping its data in SQLite on its own
# volume. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034
# cspell:words zenml zenmldocker

# Catalog
STACK_STATUS["zenml"]=available
STACK_NAMES["zenml"]="ZenML"
STACK_RAM_MB["zenml"]=1000
STACK_PHASE["zenml"]="6-mlops"
# Not postgres: the ZenML server supports only MySQL and SQLite (0.99.0's
# SQLDatabaseDriver). It uses SQLite on ailab-zenml-data. Artifacts go in the
# zenml bucket in object storage.
STACK_DEPENDS["zenml"]="object-storage"
STACK_ROLE["zenml"]=ai
STACK_SKILLS["zenml"]="ml-pipelines,mlops"
STACK_CLOUD_EQUIV["zenml"]="SageMaker Pipelines"
STACK_DOCS_URL["zenml"]="https://docs.zenml.io/"
STACK_SUMMARY["zenml"]="A ZenML server for ML pipelines."
STACK_WEB_UI["zenml"]="ailab-zenml.service"

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["zenml"]=512
STACK_MIN_CPU["zenml"]=1
STACK_DISK_GB["zenml"]=3
# zenmldocker/zenml-server is published for amd64 only.
STACK_ARCH["zenml"]=amd64
STACK_GPU["zenml"]=none

# Install
STACK_DESCRIPTIONS["zenml"]="A server for ML pipelines, their runs and artifacts"
STACK_SERVICES["zenml"]="ailab-zenml.service"
STACK_QUADLETS["zenml"]="ailab-zenml.container,ailab-zenml-data.volume,ailab-zenml.network"
STACK_VOLUMES["zenml"]="ailab-zenml-data"
# Networks the stack owns (its compose files' non-external "name:" values; never ailab-net).
STACK_NETWORKS["zenml"]="ailab-zenml"
STACK_IMAGES["zenml"]="docker.io/zenmldocker/zenml-server:0.99.0"
STACK_SCRIPTS["zenml"]="install-zenml.sh"
STACK_CONFIG_FILES["zenml"]="zenml.env"
SERVICE_INFO["ailab-zenml.service"]="ZenML:8237:http"
SERVICE_UFW_PORTS["ailab-zenml.service"]="8237/tcp"
STACK_S3_TESTED["zenml"]="garage"

# Pipelines run in JupyterLab and report to the server. The
# server reads artifacts from object storage to show them.
CROSS_CALLS+=("zenml object-storage 3900" "jupyter zenml 8237")

# zenml.env, in <dir>: what the container reads, made from .env on every
# install and update (the shipped file is an empty template). Edit .env, not
# this file. Read by the runtimes as an environment file, never sourced.
write_zenml_env() {
    local f="$1/zenml.env" g=get_env_value
    env_has ZENML_SECRETS_KEY || { : > "$f"; return 0; }  # not set up yet: install-zenml.sh does it
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        # The first start creates this admin account and skips the setup page.
        # Changing the password in .env afterwards changes nothing: change it
        # in ZenML.
        echo "ZENML_SERVER_AUTO_ACTIVATE=1"
        echo "ZENML_DEFAULT_USER_NAME=$($g ZENML_ADMIN_USER 2>/dev/null || echo admin)"
        echo "ZENML_DEFAULT_USER_PASSWORD=$($g ZENML_ADMIN_PASSWORD 2>/dev/null || true)"
        # Encrypts the secrets ZenML keeps (like the S3 key for the artifact
        # store). Without it they can't be read: keep it with the backups.
        echo "ZENML_SECRETS_STORE_TYPE=sql"
        echo "ZENML_SECRETS_STORE_ENCRYPTION_KEY=$($g ZENML_SECRETS_KEY)"
        # Signs logins. Left unset, ZenML makes a new one on every start and
        # everyone has to log in again.
        echo "ZENML_SERVER_JWT_SECRET_KEY=$($g ZENML_JWT_SECRET 2>/dev/null || true)"
    } > "$f.new"
    chmod 600 "$f.new"
    mv -f "$f.new" "$f"
}
