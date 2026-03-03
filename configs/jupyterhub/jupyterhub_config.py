# JupyterLab configuration for homelab deployment
# This is automatically generated at startup if not present

c = get_config()  # noqa: F821

# --- Server ---
c.ServerApp.ip = "0.0.0.0"
c.ServerApp.port = 8000
c.ServerApp.open_browser = False
c.ServerApp.token = ""
c.ServerApp.password = ""
c.ServerApp.allow_root = True

# --- File system ---
c.ServerApp.notebook_dir = "/workspace"
c.ServerApp.root_dir = "/workspace"

# --- Security ---
# Token auth disabled (homelab environment, LAN-only)
c.ServerApp.disable_check_xsrf = True
