### Added

- **Open WebUI** stack: a chat page at port 8080 for the models behind the LLM gateway (`./scripts/install-open-webui.sh`). It talks to LiteLLM only, with its master key; the first account made becomes the admin. Adds `WEBUI_SECRET_KEY` to `.env`.
