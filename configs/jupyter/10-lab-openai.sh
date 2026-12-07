# Sourced by the Jupyter image before the server starts (before-notebook.d).
# Points OpenAI-compatible clients at the LiteLLM gateway. Both values come
# from .env, where install-jupyter.sh writes them.
export OPENAI_BASE_URL="${LAB_OPENAI_BASE_URL:-http://host.containers.internal:4000/v1}"
export OPENAI_API_KEY="${LAB_OPENAI_API_KEY:-}"
