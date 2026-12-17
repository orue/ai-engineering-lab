# shellcheck shell=bash
# open-webui: in the catalog, no installer yet. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034

# Catalog
STACK_STATUS["open-webui"]=planned
STACK_NAMES["open-webui"]="Open WebUI"
STACK_TIER["open-webui"]=optional
STACK_RAM_MB["open-webui"]=1000
STACK_PHASE["open-webui"]="5-ai"
STACK_DEPENDS["open-webui"]="llm"
STACK_ROLE["open-webui"]=ai
STACK_SKILLS["open-webui"]="chat-ui,prompting"
STACK_CLOUD_EQUIV["open-webui"]="-"
STACK_DOCS_URL["open-webui"]="https://docs.openwebui.com/"
STACK_SUMMARY["open-webui"]="A chat interface for the models behind the gateway."

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["open-webui"]=512
STACK_MIN_CPU["open-webui"]=1
STACK_DISK_GB["open-webui"]=5
STACK_ARCH["open-webui"]=both
STACK_GPU["open-webui"]=none
