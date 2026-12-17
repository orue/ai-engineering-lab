# shellcheck shell=bash
# qdrant: in the catalog, no installer yet. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034

# Catalog
STACK_STATUS["qdrant"]=planned
STACK_NAMES["qdrant"]="Qdrant"
STACK_TIER["qdrant"]=optional
STACK_RAM_MB["qdrant"]=1500
STACK_PHASE["qdrant"]="5-ai"
STACK_ROLE["qdrant"]=ai
STACK_SKILLS["qdrant"]="vector-database,retrieval"
STACK_CLOUD_EQUIV["qdrant"]="OpenSearch / Pinecone"
STACK_DOCS_URL["qdrant"]="https://qdrant.tech/documentation/"
STACK_SUMMARY["qdrant"]="Qdrant, a dedicated vector database."

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["qdrant"]=512
STACK_MIN_CPU["qdrant"]=1
STACK_DISK_GB["qdrant"]=5
STACK_ARCH["qdrant"]=both
STACK_GPU["qdrant"]=none
