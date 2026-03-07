# JupyterLab configuration for homelab deployment
# This is automatically generated at startup if not present

import os

c = get_config()  # noqa: F821

# --- Server ---
c.ServerApp.ip = "0.0.0.0"
c.ServerApp.port = 8000
c.ServerApp.open_browser = False
c.ServerApp.allow_root = True

# --- Authentication ---
# Token is read from the JUPYTER_TOKEN environment variable (set in .env).
# To switch to password auth instead, comment out the token line and set:
#   c.ServerApp.password = "argon2:..."
# Generate a password hash with: python -c "from jupyter_server.auth import passwd; print(passwd())"
c.ServerApp.token = os.environ.get("JUPYTER_TOKEN", "")

# --- File system ---
c.ServerApp.notebook_dir = "/workspace"
c.ServerApp.root_dir = "/workspace"

# --- Security ---
c.ServerApp.disable_check_xsrf = False
