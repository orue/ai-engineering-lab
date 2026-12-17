# shellcheck shell=bash
# forgejo: in the catalog, no installer yet. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034

# Catalog
STACK_STATUS["forgejo"]=planned
STACK_NAMES["forgejo"]="Forgejo + runner"
STACK_TIER["forgejo"]=optional
STACK_RAM_MB["forgejo"]=2000
STACK_PHASE["forgejo"]="6-mlops"
STACK_ROLE["forgejo"]=platform
STACK_SKILLS["forgejo"]="git,ci-cd"
STACK_CLOUD_EQUIV["forgejo"]="GitHub + Actions"
STACK_DOCS_URL["forgejo"]="https://forgejo.org/docs/latest/"
STACK_SUMMARY["forgejo"]="A Git server with CI runners."

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["forgejo"]=1024
STACK_MIN_CPU["forgejo"]=2
STACK_DISK_GB["forgejo"]=10
STACK_ARCH["forgejo"]=both
STACK_GPU["forgejo"]=none
