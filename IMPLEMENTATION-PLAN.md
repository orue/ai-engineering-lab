# Implementation Plan — UX/UI Overhaul

Improve the install.sh menu system and all script UX for consistency, visual appeal, and usability. Each step is a separate commit.

---

## Phase 1 — Color Scheme & Shared UI Library

### Step 1: Adopt Catppuccin Macchiato palette in lib-homelab.sh

**Files:** `scripts/lib-homelab.sh`

**What:**
- Replace generic ANSI colors with Catppuccin Macchiato 256-color palette
- Map semantic roles to palette colors:
  - Headers/borders: `Lavender` (#b7bdf8)
  - Accent/keys: `Mauve` (#c6a0f6)
  - Success: `Green` (#a6da95)
  - Warning: `Yellow` (#eed49f)
  - Error: `Red` (#ed8796)
  - Info: `Blue` (#8aadf4)
  - Dimmed: `Overlay0` (#6e738d)
  - Text: `Text` (#cad3f5)
  - Subtext: `Subtext0` (#a5adcb)
- Add shared UI helper functions:
  - `print_header "Title"` — consistent bordered header across all scripts
  - `print_separator` — horizontal line
  - `print_menu_item "key" "label"` — consistent menu item formatting
  - `print_success "msg"`, `print_warning "msg"`, `print_error "msg"`
  - `print_section "title"` — section header (bold)
  - `print_legend` — status legend

**Why:** Single source of truth for colors and UI components. All scripts become consistent by sourcing this file.

---

### Step 2: Source lib-homelab.sh in all scripts consistently

**Files:** `scripts/backup.sh`, `scripts/ufw-setup.sh`

**What:**
- Add `source "$SCRIPT_DIR/lib-homelab.sh"` to `backup.sh` and `ufw-setup.sh` (currently missing)
- Replace all hardcoded echo formatting with shared helper functions
- Standardize menu prompt to `"  Choose: "` everywhere (currently mixed: "Choice:", "Select:", "Choose:")

---

## Phase 2 — Main Menu (install.sh) UX Overhaul

### Step 3: Redesign the main menu layout

**Files:** `scripts/install.sh`

**What — Status section improvements:**
- Group services by stack with visual grouping (indented sub-services)
- Show port numbers next to running services for quick reference
- Add memory usage summary (total container memory) at the bottom of status
- Show stack count: "3 of 9 stacks installed"

**What — Menu reorganization:**
- Reorganize menu into clearer groups with visual separation:
  ```
  Stacks                          Tools
    i) Install a stack              h) Health check
    u) Uninstall a stack            r) Restart a service
    8) Install ALL stacks           e) Edit .env
                                    b) Backup / x) Restore
  Manage
    t) Update containers          System
    d) Destroy containers           a) Architecture: single server
    m) Migrate stack                c) Configure servers
                                    f) Firewall (UFW)
                                    p) Setup Podman
  q) Quit
  ```
- Use 2-column layout for menu items to reduce vertical space
- Add port numbers in dimmed text next to relevant services
- Move `s) Show service status` — redundant since status shows at the top of every loop
- Move `v) Check Podman health` into `p) Setup Podman` (redundant standalone entry)

**What — Header improvements:**
- Add system info line: hostname, IP, uptime, container count
- Show Podman version and storage usage in the header area

---

### Step 4: Improve the install/uninstall submenus

**Files:** `scripts/install.sh`

**What:**
- Show installed status next to each stack in install menu (✓ installed / not installed)
- In uninstall menu, only show installed stacks (currently shows all)
- Add confirmation prompt before uninstall with volume warning
- Show brief description of each stack in install menu:
  ```
    1) PostgreSQL + pgAdmin          Database + admin UI
    2) Web Server (Caddy + Node.js)  Reverse proxy + Node.js app
    3) MongoDB                       Document database
  ```

---

### Step 5: Improve server info display

**Files:** `scripts/install.sh`

**What:**
- In multi-server mode, show a table-style server overview:
  ```
  ┌──────────┬──────────────┬─────────────────────────┐
  │ Server   │ IP           │ Stacks                  │
  ├──────────┼──────────────┼─────────────────────────┤
  │ ziggy ●  │ 10.0.0.10    │ postgresql, mongodb, …  │
  │ app-srv  │ 10.0.0.11    │ webserver, dashboard    │
  └──────────┴──────────────┴─────────────────────────┘
  ```
- Show running container count per server
- Add online/offline indicator if ping is available

---

## Phase 3 — Cross-Script Consistency

### Step 6: Standardize headers across all scripts

**Files:** All scripts in `scripts/`

**What:**
- Use `print_header` from lib-homelab.sh everywhere
- Replace inconsistent header styles:
  - `=== Title ===` → bordered box
  - Plain echo → `print_header`
- Consistent "Press any key to continue" or auto-return behavior after operations
- All submenus should support `b) Back` consistently

---

### Step 7: Improve health.sh output

**Files:** `scripts/health.sh`

**What:**
- Add table borders for the health output (aligned columns)
- Group services by stack with stack name headers
- Add a summary line: "12/14 services healthy, 2 stopped"
- Color the memory column (green < 256MB, yellow < 512MB, red > 512MB)
- Add uptime column showing how long each container has been running

---

### Step 8: Improve backup.sh and restore.sh

**Files:** `scripts/backup.sh`, `scripts/restore.sh`

**What:**
- Add colors and consistent formatting (currently plain text)
- Show backup sizes and dates in restore menu
- Add progress indicator during backup/restore
- Show total backup size after completion

---

### Step 9: Improve destroy.sh visual warnings

**Files:** `scripts/destroy.sh`

**What:**
- Add a red bordered warning box for destructive operations
- Show volume sizes before deletion
- Double-confirmation for "destroy ALL"
- Show progress during multi-step destruction

---

## Phase 4 — New Features

### Step 10: Add quick-access service URLs to menu

**Files:** `scripts/install.sh`

**What:**
- New menu option: `l) Service URLs` — shows all accessible URLs/ports
- Format:
  ```
  Service URLs
    Grafana       http://localhost:3000     https://grafana.homelab.local:8443
    Prometheus    http://localhost:9090     https://prometheus.homelab.local:8443
    pgAdmin       http://localhost:5050
    JupyterHub    http://localhost:8000
    Dashboard     http://localhost:8090
  ```
- Only show running services
- Include HTTPS URLs if caddy-proxy is installed

---

### Step 11: Add service logs viewer to menu

**Files:** `scripts/install.sh`

**What:**
- New menu option: `g) View service logs`
- Submenu to select which service
- Shows last 50 lines with `journalctl --user -u <service> -n 50 --no-pager`
- Option to follow logs (`-f` flag)

---

### Step 12: Add disk/resource usage summary

**Files:** `scripts/install.sh` or `scripts/health.sh`

**What:**
- New menu option or section in health check
- Show:
  - Total Podman image storage usage (`podman system df`)
  - Volume sizes per stack
  - Container memory usage summary
  - Disk space available on the host

---

## Execution Checklist

| Step | Phase | Description | Status |
|------|-------|-------------|--------|
| 1 | Colors | Catppuccin Macchiato palette + UI helpers | Pending |
| 2 | Colors | Source lib-homelab.sh in all scripts | Pending |
| 3 | Menu | Redesign main menu layout | Pending |
| 4 | Menu | Improve install/uninstall submenus | Pending |
| 5 | Menu | Improve server info display | Pending |
| 6 | Consistency | Standardize headers across scripts | Pending |
| 7 | Consistency | Improve health.sh output | Pending |
| 8 | Consistency | Improve backup.sh and restore.sh | Pending |
| 9 | Consistency | Improve destroy.sh warnings | Pending |
| 10 | Feature | Service URLs quick-access | Pending |
| 11 | Feature | Service logs viewer | Pending |
| 12 | Feature | Disk/resource usage summary | Pending |
