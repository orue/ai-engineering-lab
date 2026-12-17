# shellcheck shell=bash
# mongodb: in the catalog, no installer yet. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034

# Catalog
STACK_STATUS["mongodb"]=planned
STACK_NAMES["mongodb"]="MongoDB"
STACK_TIER["mongodb"]=optional
STACK_RAM_MB["mongodb"]=1000
STACK_PHASE["mongodb"]="1-database"
STACK_ROLE["mongodb"]=data
STACK_SKILLS["mongodb"]="document-database,nosql"
STACK_CLOUD_EQUIV["mongodb"]="DocumentDB"
STACK_DOCS_URL["mongodb"]="https://www.mongodb.com/docs/"
STACK_SUMMARY["mongodb"]="MongoDB, a document database."

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["mongodb"]=512
STACK_MIN_CPU["mongodb"]=1
STACK_DISK_GB["mongodb"]=5
STACK_ARCH["mongodb"]=both
STACK_GPU["mongodb"]=none
