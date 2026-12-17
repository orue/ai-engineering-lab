# shellcheck shell=bash
# n8n: in the catalog, no installer yet. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034

# Catalog
STACK_STATUS["n8n"]=planned
STACK_NAMES["n8n"]="n8n"
STACK_TIER["n8n"]=optional
STACK_RAM_MB["n8n"]=750
STACK_PHASE["n8n"]="2-pipelines"
STACK_DEPENDS["n8n"]="postgres"
STACK_ROLE["n8n"]=data
STACK_SKILLS["n8n"]="workflow-automation,integration"
STACK_CLOUD_EQUIV["n8n"]="Step Functions"
STACK_DOCS_URL["n8n"]="https://docs.n8n.io/"
STACK_SUMMARY["n8n"]="n8n for visual workflow automation."

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["n8n"]=512
STACK_MIN_CPU["n8n"]=1
STACK_DISK_GB["n8n"]=3
STACK_ARCH["n8n"]=both
STACK_GPU["n8n"]=none
