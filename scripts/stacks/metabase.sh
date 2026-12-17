# shellcheck shell=bash
# metabase: in the catalog, no installer yet. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034

# Catalog
STACK_STATUS["metabase"]=planned
STACK_NAMES["metabase"]="Metabase"
STACK_TIER["metabase"]=optional
STACK_RAM_MB["metabase"]=1500
STACK_PHASE["metabase"]="1-database"
STACK_DEPENDS["metabase"]="postgres"
STACK_ROLE["metabase"]=data
STACK_SKILLS["metabase"]="bi,dashboards,sql"
STACK_CLOUD_EQUIV["metabase"]="QuickSight"
STACK_DOCS_URL["metabase"]="https://www.metabase.com/docs/"
STACK_SUMMARY["metabase"]="Metabase for charts and dashboards over your data."

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["metabase"]=1024
STACK_MIN_CPU["metabase"]=1
STACK_DISK_GB["metabase"]=3
STACK_ARCH["metabase"]=both
STACK_GPU["metabase"]=none
