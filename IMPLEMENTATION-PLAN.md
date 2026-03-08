# Implementation Plan — UX/UI Overhaul (Bash + Gum)

Improve all scripts for consistency, visual appeal, and usability using [Gum](https://github.com/charmbracelet/gum) for terminal UI components with Catppuccin Macchiato theming. Each step is a separate commit.

**Approach:** Stay with Bash (natural for shell glue code) + add `gum` for menus, tables, spinners, confirmations, and styled output. All scripts gracefully fall back to plain bash if `gum` is not installed.

---

## Phase 1 — Foundation

### Step 1: Centralize all stack data in lib-homelab.sh

**Files:** `scripts/lib-homelab.sh`, `scripts/install.sh`, `scripts/destroy.sh`, `scripts/update.sh`, `scripts/migrate.sh`, `scripts/restore.sh`, `scripts/backup.sh`, `scripts/health.sh`

**What:**
- Move all stack definitions into `lib-homelab.sh` as the single source of truth:
  - `STACK_ORDER`, `STACK_NAMES`, `STACK_SERVICES`, `STACK_QUADLETS`, `STACK_SCRIPTS`
  - `STACK_VOLUMES` (currently only in backup.sh, restore.sh, destroy.sh)
  - `STACK_IMAGES` (currently only in destroy.sh, update.sh)
  - `STACK_PORTS` (new — port/protocol per service for health checks, URLs, and UFW)
  - `STATUS_LINES` (display name → service mapping)
- Remove duplicate definitions from all other scripts — they just source `lib-homelab.sh`
- Add `STACK_DESCRIPTIONS` for install menu context:
  ```bash
  declare -A STACK_DESCRIPTIONS=(
      [postgresql]="Database + admin UI"
      [webserver]="Reverse proxy + Node.js app"
      [mongodb]="Document database"
      [ollama]="Local LLM inference"
      [jupyterhub]="Jupyter notebooks"
      [python]="FastAPI/Flask/Django backend"
      [dashboard]="Service overview page"
      [caddy-proxy]="TLS reverse proxy"
      [monitoring]="Metrics + dashboards"
  )
  ```

**Why:** Currently stack data is duplicated across 5+ scripts. Adding a new stack means editing 5 files. This is the #1 maintenance pain point and must be fixed before any UI work.

---

### Step 2: Add gum integration with bash fallback

**Files:** `scripts/lib-homelab.sh`, `scripts/setup-podman.sh`, `docs/INSTALL-PODMAN.md`

**What:**
- Add `gum` detection in `lib-homelab.sh`:
  ```bash
  HAS_GUM=false
  command -v gum &>/dev/null && HAS_GUM=true
  ```
- Add wrapper functions that use `gum` when available, fall back to bash:
  - `ui_choose "prompt" "option1" "option2" ...` → `gum choose` or numbered `read` menu
  - `ui_confirm "message"` → `gum confirm` or `read -rp "(y/N)"`
  - `ui_spin "message" command...` → `gum spin` or plain command with echo
  - `ui_style "text" --flag...` → `gum style` or `echo -e` with ANSI
  - `ui_table` → `gum table` or printf-formatted columns
  - `ui_header "title"` → `gum style` bordered box or ASCII box
  - `ui_input "prompt" "default"` → `gum input` or `read -rp`
  - `ui_filter "option1" "option2" ...` → `gum filter` (fuzzy search) or `ui_choose` fallback
- Set Catppuccin Macchiato theme via `GUM_*` environment variables:
  ```bash
  export GUM_CHOOSE_CURSOR_FOREGROUND="#c6a0f6"    # Mauve
  export GUM_CHOOSE_SELECTED_FOREGROUND="#a6da95"   # Green
  export GUM_CONFIRM_PROMPT_FOREGROUND="#cad3f5"    # Text
  export GUM_SPIN_SPINNER_FOREGROUND="#c6a0f6"      # Mauve
  export GUM_INPUT_CURSOR_FOREGROUND="#c6a0f6"      # Mauve
  export GUM_INPUT_PROMPT_FOREGROUND="#8aadf4"       # Blue
  export GUM_FILTER_INDICATOR_FOREGROUND="#c6a0f6"  # Mauve
  export GUM_FILTER_MATCH_FOREGROUND="#a6da95"      # Green
  ```
- Add optional `gum` install step to `setup-podman.sh` and docs:
  ```bash
  # Ubuntu 24.04
  sudo mkdir -p /etc/apt/keyrings
  curl -fsSL https://repo.charm.sh/apt/gpg.key | sudo gpg --dearmor -o /etc/apt/keyrings/charm.gpg
  echo "deb [signed-by=/etc/apt/keyrings/charm.gpg] https://repo.charm.sh/apt/ * *" | sudo tee /etc/apt/sources.list.d/charm.list
  sudo apt update && sudo apt install gum
  ```
- Update Catppuccin Macchiato ANSI colors in `lib-homelab.sh` (used by fallback):
  ```bash
  # Catppuccin Macchiato palette (256-color approximations)
  RED='\033[38;5;211m'      # #ed8796
  GREEN='\033[38;5;150m'    # #a6da95
  YELLOW='\033[38;5;222m'   # #eed49f
  BLUE='\033[38;5;111m'     # #8aadf4
  MAUVE='\033[38;5;183m'    # #c6a0f6
  CYAN='\033[38;5;152m'     # #8bd5ca (Teal)
  DIM='\033[38;5;243m'      # #6e738d (Overlay0)
  TEXT='\033[38;5;252m'      # #cad3f5
  LAVENDER='\033[38;5;147m' # #b7bdf8
  ```

**Why:** Gum gives beautiful select menus, confirmations, spinners, tables, and styled text from bash. Fallback functions ensure scripts work without gum installed.

---

### Step 3: Source lib-homelab.sh in all scripts

**Files:** `scripts/backup.sh`, `scripts/ufw-setup.sh`

**What:**
- Add `source "$SCRIPT_DIR/lib-homelab.sh"` to `backup.sh` and `ufw-setup.sh` (currently missing — zero colors, no shared functions)
- Replace hardcoded `VOLUMES`, `STACK_NAMES`, and `STACK_SERVICES` in `backup.sh` and `restore.sh` with shared definitions
- Standardize all prompts to use `ui_choose` / `ui_confirm`

---

## Phase 2 — Main Menu Overhaul

### Step 4: Redesign install.sh header and status display

**Files:** `scripts/install.sh`

**What — Header:**
- Use `gum style` bordered box for ASCII art header with Catppuccin theming
- Add system info line below header:
  ```
  ziggy (10.0.0.10)  •  Podman 4.9.3  •  6 containers  •  up 14d 3h
  ```
- Show deployment mode inline with header

**What — Status display:**
- Replace manual 3-column echo with `gum table` or styled columns
- Group services by stack visually:
  ```
  ● PostgreSQL :5432    ● Caddy Proxy :8443    ● Prometheus :9090
  ● pgAdmin    :5050    ● Dashboard   :8090    ● Grafana    :3000
  ```
- Show stack count: `5 of 9 stacks installed`
- Remove `s) Show service status` from menu (redundant — status shows on every loop)
- Remove `v) Check Podman health` from menu (fold into `p) Setup Podman`)

---

### Step 5: Redesign main menu with gum choose

**Files:** `scripts/install.sh`

**What:**
- Replace echo/read menu loop with `gum choose` (fuzzy-searchable, arrow-key navigable):
  ```bash
  action=$(ui_choose "What would you like to do?" \
      "Install a stack" \
      "Uninstall a stack" \
      "Install ALL stacks" \
      "─────────────────" \
      "Health check" \
      "Restart a service" \
      "View service logs" \
      "Service URLs" \
      "─────────────────" \
      "Update containers" \
      "Backup volumes" \
      "Restore from backup" \
      "Destroy containers" \
      "Migrate stack" \
      "─────────────────" \
      "Edit .env" \
      "Architecture: $(architecture_label)" \
      "Configure servers" \
      "Firewall (UFW)" \
      "Setup Podman" \
      "Resource usage" \
      "─────────────────" \
      "Quit")
  ```
- Separators group items into: Stacks / Operations / Manage / System
- Falls back to current numbered menu if gum not available
- Menu items are full words (not cryptic single letters)

---

### Step 6: Improve install/uninstall submenus

**Files:** `scripts/install.sh`

**What:**
- Install menu uses `gum choose` with descriptions:
  ```
  PostgreSQL + pgAdmin           Database + admin UI
  Web Server (Caddy + Node.js)   Reverse proxy + Node.js app  ✓ installed
  MongoDB                        Document database
  ```
- Show ✓ next to already-installed stacks
- Uninstall menu only lists installed stacks (currently shows all 9)
- Add `gum confirm` before uninstall: "Uninstall MongoDB? Volumes will be preserved."
- Install ALL uses `gum spin` per stack for progress

---

### Step 7: Improve server info display

**Files:** `scripts/install.sh`

**What:**
- Multi-server mode uses `gum table` for server overview:
  ```
  Server     IP            Stacks                        Status
  ziggy      10.0.0.10     postgresql, mongodb, ollama    ● this machine
  app-srv    10.0.0.11     webserver, dashboard
  ```
- Single-server mode shows a clean one-liner
- Architecture toggle uses `gum confirm` instead of raw read

---

## Phase 3 — Cross-Script Consistency

### Step 8: Standardize all script headers and menus

**Files:** All scripts in `scripts/`

**What:**
- Replace all header styles with `ui_header`:
  - `setup-podman.sh`: Box header → `ui_header "Podman Setup — Ubuntu 24.04"`
  - `setup-servers.sh`: Box header → `ui_header "Server Setup"`
  - `destroy.sh`, `update.sh`, `health.sh`, `restore.sh`, `migrate.sh`: `=== Title ===` → `ui_header`
  - `backup.sh`: Plain text → `ui_header`
  - `ufw-setup.sh`: Plain text → `ui_header`
  - `install-*.sh`: Plain text → `ui_header`
- Replace all numbered menus with `ui_choose`
- Replace all confirmations with `ui_confirm`
- Replace all text inputs with `ui_input`
- Step indicators (e.g., `[3/8] Configuring...`) use `gum spin` where appropriate

---

### Step 9: Improve health.sh output

**Files:** `scripts/health.sh`

**What:**
- Use `gum table` for aligned output:
  ```
  Service           Status    Health    Port     Memory     Uptime
  postgresql        ● run     ✓ pass    :5432    234.5MB    14d 3h
  pgadmin           ● run     ✓ pass    :5050    128.2MB    14d 3h
  mongodb           ● stop    ✗ fail    :27017   n/a        —
  ```
- Add uptime column (`podman inspect --format '{{.State.StartedAt}}'`)
- Color memory values (green < 256MB, yellow < 512MB, red > 512MB)
- Summary line at bottom: `"10/14 services running  •  Total memory: 2.1GB"`
- Use `gum style` for the summary box

---

### Step 10: Improve backup.sh, restore.sh, destroy.sh

**Files:** `scripts/backup.sh`, `scripts/restore.sh`, `scripts/destroy.sh`

**What — backup.sh:**
- Add colors via lib-homelab.sh (currently has none)
- Stack selection via `ui_choose`
- Progress with `gum spin` during volume export
- Show backup size after completion

**What — restore.sh:**
- Backup selection via `ui_choose` with dates and sizes
- Confirmation via `ui_confirm`
- Progress with `gum spin` during volume import

**What — destroy.sh:**
- Warning box via `gum style --border double --foreground "#ed8796"`:
  ```
  ╔═══════════════════════════════════════════╗
  ║  ⚠  This will permanently delete:        ║
  ║     Stack:   MongoDB                      ║
  ║     Volumes: mongodb-data                 ║
  ║     Images:  docker.io/library/mongo:8.0  ║
  ╚═══════════════════════════════════════════╝
  ```
- Double-confirmation for "destroy ALL" via `gum input --placeholder "type YES"`
- Progress with `gum spin` during multi-step destruction

---

## Phase 4 — New Features

### Step 11: Add service URLs display

**Files:** `scripts/install.sh` (or `scripts/lib-homelab.sh`)

**What:**
- New menu option: "Service URLs"
- Uses `STACK_PORTS` data to build URL list
- Only shows running services
- If caddy-proxy is installed, also shows HTTPS URLs:
  ```
  Service        Direct                  HTTPS
  Grafana        http://localhost:3000    https://grafana.homelab.local:8443
  Prometheus     http://localhost:9090    https://prometheus.homelab.local:8443
  pgAdmin        http://localhost:5050    —
  JupyterHub     http://localhost:8000    https://jupyter.homelab.local:8443
  Dashboard      http://localhost:8090    https://dashboard.homelab.local:8443
  ```
- Output via `gum table` or formatted printf

---

### Step 12: Add service logs viewer

**Files:** `scripts/install.sh`

**What:**
- New menu option: "View service logs"
- Select service via `ui_choose` (only installed services)
- Shows last 50 lines: `journalctl --user -u <service> -n 50 --no-pager`
- Option to follow: `journalctl --user -u <service> -f` (Ctrl+C to exit)
- Uses `gum pager` for scrollable output if available

---

### Step 13: Add resource usage summary

**Files:** `scripts/install.sh` or `scripts/health.sh`

**What:**
- New menu option: "Resource usage"
- Shows via `gum table`:
  ```
  Resource          Used        Available
  Disk (/)          45.2 GB     200 GB
  Podman images     3.8 GB      —
  Podman volumes    1.2 GB      —
  Container memory  2.1 GB      16 GB
  ```
- Per-stack volume breakdown:
  ```
  Stack             Volumes              Size
  PostgreSQL        postgresql-data      850 MB
  Monitoring        prometheus-data      320 MB
                    grafana-data         45 MB
  ```
- Uses `podman system df`, `df -h`, `podman stats`

---

## Phase 5 — Polish

### Step 14: Add install-gum.sh helper script

**Files:** `scripts/install-gum.sh` (new)

**What:**
- Standalone script to install `gum` on Ubuntu 24.04
- Also callable from `setup-podman.sh` as optional step
- Detects if already installed, shows version
- Adds Charm apt repository and installs `gum`

---

### Step 15: Update documentation

**Files:** `README.md`, `docs/INSTALL-PODMAN.md`

**What:**
- Add `gum` as optional dependency in README prerequisites
- Show before/after screenshots or terminal recordings
- Update INSTALL-PODMAN.md with gum install instructions
- Note: "All scripts work without gum — it enhances the UI but is not required"

---

## Execution Checklist

| Step | Phase | Description | Status |
|------|-------|-------------|--------|
| 1 | Foundation | Centralize stack data in lib-homelab.sh | Pending |
| 2 | Foundation | Add gum integration + Catppuccin theme + bash fallback | Pending |
| 3 | Foundation | Source lib-homelab.sh in backup.sh and ufw-setup.sh | Pending |
| 4 | Menu | Redesign header and status display | Pending |
| 5 | Menu | Redesign main menu with gum choose | Pending |
| 6 | Menu | Improve install/uninstall submenus | Pending |
| 7 | Menu | Improve server info display | Pending |
| 8 | Consistency | Standardize all script headers and menus | Pending |
| 9 | Consistency | Improve health.sh output | Pending |
| 10 | Consistency | Improve backup.sh, restore.sh, destroy.sh | Pending |
| 11 | Feature | Service URLs display | Pending |
| 12 | Feature | Service logs viewer | Pending |
| 13 | Feature | Resource usage summary | Pending |
| 14 | Polish | install-gum.sh helper script | Pending |
| 15 | Polish | Update documentation | Pending |
