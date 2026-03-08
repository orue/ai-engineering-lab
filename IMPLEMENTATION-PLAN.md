# Implementation Plan

Each step is a separate task and a separate commit. Review and modify any decisions before asking me to run a step. Steps are ordered by priority (critical fixes first, then improvements, then features).

**How to use:** Tell me "run step N" and I'll implement it. If you want to change a decision (e.g., swap Nginx for Caddy), tell me before I start.

---

## Phase 1 — Critical Fixes

### Step 1: Add authentication to JupyterHub

**Files:** `configs/jupyterhub/jupyterhub_config.py`, `.env.example`

**What:**
- Add a `JUPYTER_TOKEN` variable to `.env.example`
- Configure `c.ServerApp.token` to read from the environment variable
- Re-enable CSRF protection (`disable_check_xsrf = False`)
- Keep `allow_root = True` (needed for container context)
- Add a comment explaining how to switch to password-based auth

**Decision point:** Token-based auth (simple, default) vs password-based auth vs both?

**Commit message:** `fix: add token authentication to JupyterHub`

---

### Step 2: Add `set -euo pipefail` to setup-servers.sh and ufw-setup.sh

**Files:** `scripts/setup-servers.sh`, `scripts/ufw-setup.sh`

**What:**
- Add `set -euo pipefail` after the shebang line in both scripts
- Audit for any unbound variable references that would break with `-u` (add `${VAR:-}` defaults where needed)

**Commit message:** `fix: add strict mode to setup-servers.sh and ufw-setup.sh`

---

### Step 3: Add `mktemp` error checking to installer scripts

**Files:** `scripts/install-dashboard.sh`, `scripts/install-webserver.sh`, and any other scripts using `mktemp`

**What:**
- Add `|| { echo "Failed to create temp file"; exit 1; }` after each `mktemp` call
- Ensure temp files are cleaned up in a trap

**Commit message:** `fix: add error handling for temp file creation in installers`

---

## Phase 2 — Security Improvements

### Step 4: Sanitize dashboard markdown rendering

**Files:** `configs/dashboard/app.js`, `configs/dashboard/index.html`

**What:**
- Add DOMPurify (lightweight, ~7 KB) to sanitize HTML output from `marked.parse()`
- Load it alongside `marked.min.js` in `index.html`
- Wrap the render call: `viewer.innerHTML = DOMPurify.sanitize(marked.parse(md))`

**Decision point:** Use DOMPurify (recommended) vs `marked`'s built-in sanitizer vs a CSP header approach?

**Commit message:** `fix: sanitize markdown rendering in dashboard`

---

### Step 5: Fix MongoDB bind address

**Files:** `configs/mongodb/mongod.conf`

**What:**
- Change `bindIp: 0.0.0.0` to `bindIp: 127.0.0.1` since the container port mapping already handles external access
- The published port `27017:27017` in the quadlet still allows access from the host

**Decision point:** Bind to `127.0.0.1` only (more secure) vs keep `0.0.0.0` (needed if other containers on different networks must connect directly)?

**Commit message:** `fix: restrict MongoDB bind address to localhost`

---

### Step 6: Add `.env` validation to install.sh

**Files:** `scripts/install.sh`, `scripts/lib-homelab.sh`

**What:**
- Add a `validate_env()` function to `lib-homelab.sh`
- Check that required env vars exist and are not empty
- Warn (not block) if passwords still match `changeme_*` defaults
- Run validation before any stack installation

**Commit message:** `feat: add .env validation before installation`

---

## Phase 3 — Consistency & Cleanup

### Step 7: Fix minor code quality issues

**Files:** `configs/nginx/default.conf`, `configs/dashboard/style.css`, `scripts/backup.sh`

**What:**
- Quote nginx header value: `add_header Content-Type "text/plain";`
- Remove dead CSS selectors (`.service-card .card-link a` rules at lines 443-447)
- Quote array expansion in `backup.sh` line 64

**Commit message:** `fix: minor code quality issues in nginx, css, and backup script`

---

### Step 8: Add health checks to containers missing them

**Files:** `quadlets/mongodb/mongodb.container`, `quadlets/ollama/ollama.container`, `quadlets/ollama/ollama-gpu.container`, `quadlets/python/python.container`, `quadlets/webserver/nginx.container`, `quadlets/webserver/node.container`, `quadlets/dashboard/dashboard.container`

**What:**
- MongoDB: `HealthCmd=mongosh --eval "db.runCommand('ping').ok" --quiet`
- Ollama (both): `HealthCmd=curl -sf http://localhost:11434/api/tags || exit 1`
- Python: `HealthCmd=curl -sf http://localhost:8000/ || exit 1`
- Nginx: `HealthCmd=curl -sf http://localhost:80/ || exit 1`
- Dashboard: `HealthCmd=curl -sf http://localhost:80/ || exit 1`
- All get `HealthInterval=30s`, `HealthTimeout=10s`, `HealthRetries=5` (matching PostgreSQL's pattern)

**Decision point:** Should Node.js also get a health check? It doesn't publish a port directly (proxied via Nginx), so a health check would need to hit port 3000 internally.

**Commit message:** `feat: add health checks to all container quadlets`

---

### Step 9: Add container resource limits

**Files:** All `.container` quadlet files

**What:**
- Ollama: `PodmanArgs=--memory=4g` (or configurable)
- PostgreSQL: `PodmanArgs=--memory=1g`
- MongoDB: `PodmanArgs=--memory=1g`
- JupyterHub: `PodmanArgs=--memory=2g`
- Lighter services (nginx, node, python, pgadmin, dashboard): `PodmanArgs=--memory=512m`

**Decision point:** What are the actual RAM specs of your server(s)? I'll adjust limits accordingly. Also: hard limits (`--memory`) vs soft limits (`--memory-reservation`) vs both?

**Commit message:** `feat: add memory limits to container quadlets`

---

### Step 10: Pin image versions for stability

**Files:** `quadlets/ollama/ollama.container`, `quadlets/ollama/ollama-gpu.container`

**What:**
- Replace `ollama/ollama:latest` with a pinned version (e.g., `ollama/ollama:0.6`)
- All other images are already pinned (postgres:17, mongo:8.0, node:24-alpine, etc.)

**Decision point:** Pin to a specific minor version (e.g., `0.6.2`) or a major version (e.g., `0.6`)? Do you want to also pin `nginx:stable-alpine`, `caddy:alpine`, `python:3.13-slim` to patch versions?

**Commit message:** `chore: pin Ollama image version`

---

## Phase 4 — New Scripts

### Step 11: Add `scripts/health.sh` — CLI health checker

**Files:** `scripts/health.sh` (new)

**What:**
- Check all running container services via `systemctl --user`
- For services with health checks, report healthy/unhealthy
- For services with published ports, do a quick connectivity test
- Color-coded output (green/red/yellow)
- Support `./scripts/health.sh [stack]` for per-stack checks

**Commit message:** `feat: add CLI health check script`

---

### Step 12: Add `scripts/restore.sh` — backup restore tool

**Files:** `scripts/restore.sh` (new)

**What:**
- List available backups from the backup directory
- Interactive menu to select a backup to restore
- Stop the target service, restore the volume, restart the service
- Confirm before overwriting existing data
- Support both per-stack and full restores

**Commit message:** `feat: add backup restore script`

---

### Step 13: Document `podman auto-update`

**Files:** `docs/AUTO-UPDATE.md` (new), `README.md` (add link)

**What:**
- Explain what `AutoUpdate=registry` does in the quadlets
- Show how to enable the systemd timer: `systemctl --user enable --now podman-auto-update.timer`
- Show how to run a manual update: `podman auto-update`
- Explain the difference between `AutoUpdate=registry` and `AutoUpdate=local`
- Link from README's service management section

**Commit message:** `docs: add auto-update guide`

---

## Phase 5 — Documentation Fixes

### Step 14: Fix REMOTE-ACCESS.md truncation and model reference

**Files:** `docs/REMOTE-ACCESS.md`, `docs/PYTHON-BACKEND.md`

**What:**
- Verify and fix the ending of REMOTE-ACCESS.md (appears truncated at line 123)
- Update `llama3` reference to `llama3.2` in PYTHON-BACKEND.md for consistency with OLLAMA.md
- Update README project structure to mention `configs/jupyterhub/Dockerfile`

**Commit message:** `docs: fix truncated file, update model references, fix project structure`

---

### Step 15: Add log rotation documentation

**Files:** `docs/LOG-MANAGEMENT.md` (new), `README.md` (add link)

**What:**
- Document journald log growth and how to manage it
- Show `journalctl --vacuum-size=500M` and `journalctl --vacuum-time=30d`
- Optionally include a systemd override for container log size limits
- Link from README troubleshooting section

**Commit message:** `docs: add log management guide`

---

## Phase 6 — Feature Additions

### Step 16: Add TLS/HTTPS support via Caddy

**Files:** `docs/HTTPS-SETUP.md` (new), `README.md` (add link)

**What:**
- Document how to use Caddy (already used by dashboard) as a TLS reverse proxy for all services
- Option A: Caddy with internal CA for LAN-only HTTPS (self-signed, no public domain needed)
- Option B: Caddy with Let's Encrypt for public-facing services
- Include a sample Caddyfile that proxies all stacks
- Optionally add a `quadlets/caddy/` stack as a central reverse proxy

**Decision point:** Document-only (how to set up manually) vs add a full `caddy` reverse-proxy quadlet stack that replaces the per-service nginx?

**Commit message:** `feat: add HTTPS/TLS setup guide`

---

### Step 17: Add monitoring stack (optional)

**Files:** `quadlets/monitoring/` (new), `configs/monitoring/` (new), `scripts/install-monitoring.sh` (new), `docs/MONITORING.md` (new)

**What:**
- Add Prometheus + node-exporter for system metrics
- Add Grafana for dashboards
- Optionally add Loki + Promtail for log aggregation
- Include pre-built Grafana dashboard for container metrics
- Wire into install.sh menu

**Decision point:**
- Full stack (Prometheus + Grafana + Loki) vs lightweight (just Prometheus + Grafana)?
- Or skip Prometheus entirely and use Grafana Alloy (all-in-one)?
- What port for Grafana? (suggest 3000 or 9090)

**Commit message:** `feat: add monitoring stack with Prometheus and Grafana`

---

## Execution Checklist

| Step | Phase | Description | Status |
|------|-------|-------------|--------|
| 1 | Critical | JupyterHub auth | Pending |
| 2 | Critical | Strict mode in 2 scripts | Pending |
| 3 | Critical | mktemp error handling | Pending |
| 4 | Security | Dashboard XSS fix | Pending |
| 5 | Security | MongoDB bind address | Pending |
| 6 | Security | .env validation | Pending |
| 7 | Cleanup | Minor code quality | Pending |
| 8 | Cleanup | Container health checks | Pending |
| 9 | Cleanup | Resource limits | Pending |
| 10 | Cleanup | Pin image versions | Pending |
| 11 | Scripts | health.sh | Pending |
| 12 | Scripts | restore.sh | Pending |
| 13 | Docs | Auto-update guide | Pending |
| 14 | Docs | Fix truncated docs | Pending |
| 15 | Docs | Log management guide | Pending |
| 16 | Feature | TLS/HTTPS support | Pending |
| 17 | Feature | Monitoring stack | Pending |
