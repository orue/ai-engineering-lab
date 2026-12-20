# shellcheck shell=bash
# mlflow: experiment tracking and a model registry, with runs in the lab's
# PostgreSQL and artifacts in object storage. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034
# cspell:words psycopg boto fnmatch

# Catalog
STACK_STATUS["mlflow"]=available
STACK_NAMES["mlflow"]="MLflow"
STACK_RAM_MB["mlflow"]=1000
STACK_PHASE["mlflow"]="6-mlops"
STACK_DEPENDS["mlflow"]="postgres,object-storage"
STACK_ROLE["mlflow"]=ai
STACK_SKILLS["mlflow"]="experiment-tracking,model-registry"
STACK_CLOUD_EQUIV["mlflow"]="SageMaker / Vertex AI"
STACK_DOCS_URL["mlflow"]="https://mlflow.org/docs/latest/"
STACK_SUMMARY["mlflow"]="MLflow tracking server and model registry."
STACK_WEB_UI["mlflow"]="ailab-mlflow.service"

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["mlflow"]=512
STACK_MIN_CPU["mlflow"]=1
STACK_DISK_GB["mlflow"]=5
STACK_ARCH["mlflow"]=both
STACK_GPU["mlflow"]=none

# Install
STACK_DESCRIPTIONS["mlflow"]="Experiment tracking and a model registry"
STACK_SERVICES["mlflow"]="ailab-mlflow.service"
STACK_QUADLETS["mlflow"]="ailab-mlflow.container,ailab-mlflow-data.volume,ailab-mlflow.network"
STACK_VOLUMES["mlflow"]="ailab-mlflow-data"
# Networks the stack owns (its compose files' non-external "name:" values; never ailab-net).
STACK_NETWORKS["mlflow"]="ailab-mlflow"
STACK_IMAGES["mlflow"]="localhost/ailab-mlflow:3.18.1"
STACK_SCRIPTS["mlflow"]="install-mlflow.sh"
STACK_CONFIG_FILES["mlflow"]="mlflow.env"
SERVICE_INFO["ailab-mlflow.service"]="MLflow:5000:http"
SERVICE_UFW_PORTS["ailab-mlflow.service"]="5000/tcp"
STACK_S3_TESTED["mlflow"]="garage"

# Built here: the official image has no PostgreSQL driver and no boto3.
STACK_BUILD["mlflow"]=build
STACK_BUILD_FILES["mlflow"]="images/mlflow/Dockerfile,images/mlflow/requirements.lock"
STACK_BASE_IMAGE["mlflow"]="ghcr.io/mlflow/mlflow:v3.18.1"

# MLflow keeps runs and models in PostgreSQL and artifacts in object storage.
# JupyterLab and Airflow tasks log runs to it.
CROSS_CALLS+=("mlflow postgres 5432" "mlflow object-storage 3900" "jupyter mlflow 5000" "pipelines mlflow 5000")

# mlflow.env, in <dir>: what the container reads, made from .env on every
# install and update (the shipped file is an empty template). Edit .env, not
# this file. Read by the runtimes as an environment file, never sourced.
write_mlflow_env() {
    local f="$1/mlflow.env" g=get_env_value pg style hosts name extra
    env_has MLFLOW_DB_PASSWORD || { : > "$f"; return 0; }  # not set up yet: install-mlflow.sh does it
    load_config 2>/dev/null || true
    pg=$(lab_endpoint postgres ailab-postgres 5432 5432)
    style=$($g S3_URL_STYLE 2>/dev/null || true)
    [ "$style" = vhost ] && style=virtual || style=path
    # MLflow answers only requests whose Host header is on this list (against
    # DNS rebinding). Setting it replaces MLflow's default (localhost and
    # private addresses), so those are here too, plus the container's name for
    # other containers and this server's names. MLFLOW_ALLOWED_HOSTS in .env
    # adds more, comma-separated (fnmatch patterns, e.g. lab.example.com:*).
    hosts="localhost,localhost:*,127.0.0.1,127.0.0.1:*,ailab-mlflow,ailab-mlflow:*"
    hosts+=",host.containers.internal,host.containers.internal:*,10.*,192.168.*,172.1[6-9].*,172.2?.*,172.3[01].*"
    for name in "$(hostname -s 2>/dev/null || true)" "$(hostname -f 2>/dev/null || true)"; do
        [[ "$name" =~ ^[A-Za-z0-9.-]+$ ]] || continue
        hosts+=",$name,$name:*"
        [[ "$name" == *.* ]] || hosts+=",$name.local,$name.local:*"
    done
    extra=$($g MLFLOW_ALLOWED_HOSTS 2>/dev/null || true)
    [ -z "$extra" ] || hosts+=",$extra"
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        echo "MLFLOW_BACKEND_STORE_URI=postgresql://mlflow:$($g MLFLOW_DB_PASSWORD)@${pg}/mlflow"
        # Clients send artifacts through the server, so they need no S3 key.
        echo "MLFLOW_ARTIFACTS_DESTINATION=s3://$($g S3_BUCKET_MLFLOW 2>/dev/null || echo mlflow)/"
        echo "MLFLOW_S3_ENDPOINT_URL=$($g S3_ENDPOINT 2>/dev/null || true)"
        echo "MLFLOW_BOTO_CLIENT_ADDRESSING_STYLE=$style"
        echo "AWS_DEFAULT_REGION=$($g S3_REGION 2>/dev/null || echo garage)"
        echo "AWS_ACCESS_KEY_ID=$($g S3_ACCESS_KEY_ID 2>/dev/null || true)"
        echo "AWS_SECRET_ACCESS_KEY=$($g S3_SECRET_ACCESS_KEY 2>/dev/null || true)"
        echo "MLFLOW_SERVER_ALLOWED_HOSTS=$hosts"
    } > "$f.new"
    chmod 600 "$f.new"
    mv -f "$f.new" "$f"
}
