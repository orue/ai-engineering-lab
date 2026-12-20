# shellcheck shell=bash
# open-webui: a chat page for the models behind the LiteLLM gateway.
# Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034
# cspell:words webui

# Catalog
STACK_STATUS["open-webui"]=available
STACK_NAMES["open-webui"]="Open WebUI"
STACK_DESCRIPTIONS["open-webui"]="A chat page for the lab's models, through LiteLLM"
STACK_RAM_MB["open-webui"]=1000
STACK_PHASE["open-webui"]="5-ai"
STACK_DEPENDS["open-webui"]="llm"
STACK_ROLE["open-webui"]=ai
STACK_SKILLS["open-webui"]="chat-ui,prompting"
STACK_CLOUD_EQUIV["open-webui"]="-"
STACK_DOCS_URL["open-webui"]="https://docs.openwebui.com/"
STACK_SUMMARY["open-webui"]="A chat interface for the models behind the gateway."
STACK_WEB_UI["open-webui"]="ailab-open-webui.service"

# Install
STACK_SERVICES["open-webui"]="ailab-open-webui.service"
STACK_QUADLETS["open-webui"]="ailab-open-webui.container,ailab-open-webui-data.volume,ailab-open-webui.network"
STACK_VOLUMES["open-webui"]="ailab-open-webui-data"
# Networks the stack owns (its compose files' non-external "name:" values; never ailab-net).
STACK_NETWORKS["open-webui"]="ailab-open-webui"
STACK_IMAGES["open-webui"]="ghcr.io/open-webui/open-webui:v0.14.0"
STACK_SCRIPTS["open-webui"]="install-open-webui.sh"
STACK_CONFIG_FILES["open-webui"]="open-webui.env"
SERVICE_INFO["ailab-open-webui.service"]="Open WebUI:8080:http"
SERVICE_UFW_PORTS["ailab-open-webui.service"]="8080/tcp"

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["open-webui"]=512
STACK_MIN_CPU["open-webui"]=1
STACK_DISK_GB["open-webui"]=5
STACK_ARCH["open-webui"]=both
STACK_GPU["open-webui"]=none

# Across servers (lib-placement.sh)
CROSS_CALLS+=("open-webui llm 4000")

# open-webui.env, in <dir>: the gateway's address and key, and the session
# secret, made from .env on every install and update (the shipped file is an
# empty template). Only these reach the container, not the whole .env.
# Open WebUI copies the connection into its database on the first start; after
# that, Admin Settings → Connections is what counts.
write_open_webui_env() {
    local f="$1/open-webui.env" g=get_env_value
    if ! env_has WEBUI_SECRET_KEY; then
        : > "$f"
        return 0
    fi
    load_config 2>/dev/null || true
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        echo "WEBUI_SECRET_KEY=$($g WEBUI_SECRET_KEY)"
        echo "OPENAI_API_BASE_URL=http://$(lab_endpoint llm ailab-litellm 4000 4000)/v1"
        echo "OPENAI_API_KEY=$($g LITELLM_MASTER_KEY 2>/dev/null || true)"
    } > "$f.new"
    chmod 600 "$f.new"
    mv -f "$f.new" "$f"
}
