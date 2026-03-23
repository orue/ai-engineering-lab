# Open WebUI — Implementation Plan

Add Open WebUI as a browser-based chat interface for the Ollama stack.
Open WebUI runs as a separate Podman Quadlet container and connects to
Ollama via `host.containers.internal` (different networks — same pattern as the dashboard).

## Key Decisions

| Decision | Value | Reason |
|----------|-------|--------|
| Port | **8083** | 8080 is taken by webserver |
| Image | `ghcr.io/open-webui/open-webui:v0.6.5` | Pinned like all other stacks |
| Ollama URL | `http://host.containers.internal:11434` | Different Podman network; host gateway needed |
| Auth | Enabled by default | Docs explain how to disable for trusted LAN |
| Stack key | `open-webui` | Consistent with `caddy-proxy` naming |
| Container name | `open-webui` | Matches quadlet filename |
| Volume | `open-webui-data` | Persists users, settings, chat history |
| Memory limit | `1g` | Sufficient for the UI backend |

## Architecture

```
Desktop browser
      │
      ▼
open-webui:8083  (open-webui.network)
      │
      │  host.containers.internal:11434
      ▼
  ollama:11434   (ollama.network)
```

---

## Task List

### Task 1 — Create quadlet files
**Files:** `quadlets/open-webui/`

- `open-webui.network` — bridge network, same pattern as `ollama.network`
- `open-webui.volume` — `VolumeName=open-webui-data`
- `open-webui.container`:
  - `Image=ghcr.io/open-webui/open-webui:v0.6.5`
  - `ContainerName=open-webui`
  - `PublishPort=8083:8080`
  - `Network=open-webui.network`
  - `Volume=open-webui-data:/app/backend/data:Z`
  - `Environment=OLLAMA_BASE_URL=http://host.containers.internal:11434`
  - `PodmanArgs=--add-host=host.containers.internal:host-gateway`
  - `PodmanArgs=--memory=1g`
  - `HealthCmd=curl -sf http://localhost:8080/ || exit 1`
  - `AutoUpdate=registry`
  - `TimeoutStartSec=120` (first start downloads models index, is slow)

---

### Task 2 — Create install script
**File:** `scripts/install-open-webui.sh`

Follow the exact pattern of `install-ollama.sh`:
- `set -euo pipefail`
- `source lib-homelab.sh`
- `check_server_hint "open-webui"`
- `ui_header "Open WebUI Installer"`
- Check podman and lingering
- Warn if `.env` is missing `WEBUI_SECRET_KEY`
- Copy quadlet files to `QUADLET_DIR`
- `systemctl --user daemon-reload`
- `systemctl --user start open-webui.service`
- `ui_success` with URL `http://localhost:8083` and next steps

---

### Task 3 — Register stack in lib-homelab.sh
**File:** `scripts/lib-homelab.sh`

Add `open-webui` to every array:

```bash
STACK_ORDER=(...  "open-webui" ...)          # after "ollama"

STACK_NAMES[open-webui]="Open WebUI"
STACK_DESCRIPTIONS[open-webui]="Browser UI for Ollama"
STACK_SERVICES[open-webui]="open-webui.service"
STACK_QUADLETS[open-webui]="open-webui.container,open-webui.volume,open-webui.network"
STACK_VOLUMES[open-webui]="open-webui-data"
STACK_IMAGES[open-webui]="ghcr.io/open-webui/open-webui:v0.6.5"
STACK_SCRIPTS[open-webui]="install-open-webui.sh"

SERVICE_INFO[open-webui.service]="Open WebUI:8083:http"
SERVICE_UFW_PORTS[open-webui.service]="8083/tcp"
```

---

### Task 4 — Update Caddyfile
**File:** `configs/dashboard/Caddyfile`

Add health check proxy block (after ollama block):

```caddyfile
handle_path /api/health/open-webui {
    reverse_proxy __OPENWEBUI_HOST__:8083 {
        transport http {
            dial_timeout 3s
            response_header_timeout 3s
        }
    }
}
```

---

### Task 5 — Update dashboard app.js
**File:** `configs/dashboard/app.js`

Three changes:

1. **ICONS** — add `openwebui` SVG (chat bubble / browser window, 20x20, stroke currentColor)

2. **HTTP_SERVICES** — add after ollama entry:
   ```javascript
   { id: "openwebui", name: "Open WebUI", port: 8083, healthEndpoint: "/api/health/open-webui" }
   ```

3. **DOCS** — add after Ollama entry:
   ```javascript
   { file: "OPEN-WEBUI.md", label: "Open WebUI" }
   ```

---

### Task 6 — Update install-dashboard.sh
**File:** `scripts/install-dashboard.sh`

Four changes:

1. Add host variable:
   ```bash
   openwebui_host=$(get_stack_host "open-webui")
   ```

2. Add to localhost-resolution loop:
   ```bash
   for var in pgadmin_host ollama_host webserver_host python_host jupyterhub_host openwebui_host; do
   ```

3. Add sed substitution:
   ```bash
   sed -i.bak "s|__OPENWEBUI_HOST__|${openwebui_host}|g" "$CADDYFILE"
   ```

4. Add to config.json hosts map (before last entry — watch the trailing comma):
   ```bash
   printf '    "open-webui": "%s",\n' "$(get_stack_host open-webui)"
   ```

---

### Task 7 — Create docs/OPEN-WEBUI.md

Cover:
- What Open WebUI is (browser chat UI for Ollama)
- URL: `http://<server-ip>:8083`
- Prerequisites: Ollama running with at least one model pulled
- First launch: creating admin account
- How to switch models in the UI
- How it connects to Ollama (`host.containers.internal:11434`)
- How to disable auth (`WEBUI_AUTH=false`) for trusted LAN
- Managing the service (`systemctl` commands)
- Container name: `open-webui`

---

### Task 8 — Update docs/OLLAMA.md

In the "Option 2 — Open WebUI (browser)" section:
- Reference port **8083**
- Note Open WebUI is available as a separate stack in this homelab
- Link to `docs/OPEN-WEBUI.md`

---

### Task 9 — Commit and push

Stage all new and modified files and commit:

```
feat(open-webui): add Open WebUI stack as browser UI for Ollama
```

Files changed:
- `quadlets/open-webui/` (3 new)
- `scripts/install-open-webui.sh` (new)
- `scripts/lib-homelab.sh` (modified)
- `configs/dashboard/Caddyfile` (modified)
- `configs/dashboard/app.js` (modified)
- `scripts/install-dashboard.sh` (modified)
- `docs/OPEN-WEBUI.md` (new)
- `docs/OLLAMA.md` (modified)
