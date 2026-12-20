# shellcheck shell=bash
# qdrant: a vector database. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034

# Catalog
STACK_STATUS["qdrant"]=available
STACK_NAMES["qdrant"]="Qdrant"
STACK_DESCRIPTIONS["qdrant"]="Vector database for embeddings and search"
STACK_RAM_MB["qdrant"]=1500
STACK_PHASE["qdrant"]="5-ai"
STACK_ROLE["qdrant"]=ai
STACK_SKILLS["qdrant"]="vector-database,retrieval"
STACK_CLOUD_EQUIV["qdrant"]="OpenSearch / Pinecone"
STACK_DOCS_URL["qdrant"]="https://qdrant.tech/documentation/"
STACK_SUMMARY["qdrant"]="Qdrant, a dedicated vector database."
STACK_WEB_UI["qdrant"]="ailab-qdrant.service"

# What gets installed
STACK_SERVICES["qdrant"]="ailab-qdrant.service"
STACK_QUADLETS["qdrant"]="ailab-qdrant.container,ailab-qdrant-data.volume,ailab-qdrant.network"
STACK_VOLUMES["qdrant"]="ailab-qdrant-data"
# Networks the stack owns (its compose files' non-external "name:" values; never ailab-net).
STACK_NETWORKS["qdrant"]="ailab-qdrant"
STACK_IMAGES["qdrant"]="docker.io/qdrant/qdrant:v1.20.4"
STACK_SCRIPTS["qdrant"]="install-qdrant.sh"
STACK_CONFIG_FILES["qdrant"]="qdrant.env"
# 6333 is HTTP (REST API and the web UI), 6334 gRPC.
SERVICE_INFO["ailab-qdrant.service"]="Qdrant:6333:http"
SERVICE_UFW_PORTS["ailab-qdrant.service"]="6333,6334/tcp"

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["qdrant"]=512
STACK_MIN_CPU["qdrant"]=1
STACK_DISK_GB["qdrant"]=5
STACK_ARCH["qdrant"]=both
STACK_GPU["qdrant"]=none

# Callers on other servers (lib-placement.sh)
CROSS_CALLS+=("jupyter qdrant 6333" "pipelines qdrant 6333")

# qdrant.env, in <dir>: the API key, from QDRANT_API_KEY in .env. Kept out of
# the container's environment file so Qdrant sees no other secret.
write_qdrant_env() {
    local f="$1/qdrant.env"
    env_has QDRANT_API_KEY || { : > "$f"; return 0; }  # not set up yet: install-qdrant.sh does it
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        echo "QDRANT__SERVICE__API_KEY=$(get_env_value QDRANT_API_KEY)"
    } > "$f.new"
    chmod 600 "$f.new"
    mv -f "$f.new" "$f"
}
