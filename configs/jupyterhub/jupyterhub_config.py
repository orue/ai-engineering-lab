"""JupyterHub configuration for homelab deployment."""

import os
import nativeauthenticator

c = get_config()  # noqa: F821

# --- Authenticator ---
# Use Native Authenticator (allows self-registration)
c.JupyterHub.authenticator_class = "nativeauthenticator.NativeAuthenticator"
c.JupyterHub.template_paths = [
    os.path.join(os.path.dirname(nativeauthenticator.__file__), "templates"),
]
c.NativeAuthenticator.minimum_password_length = 8
c.NativeAuthenticator.open_signup = False

# Admin user from environment variable
admin_user = os.environ.get("JUPYTERHUB_ADMIN_USER", "admin")
c.Authenticator.admin_users = {admin_user}

# --- Spawner ---
c.JupyterHub.spawner_class = "simple"
c.Spawner.default_url = "/lab"
c.Spawner.notebook_dir = "~"

# --- Networking ---
c.JupyterHub.ip = "0.0.0.0"
c.JupyterHub.port = 8000
c.JupyterHub.bind_url = "http://0.0.0.0:8000"

# --- Data persistence ---
c.JupyterHub.data_files_path = "/srv/jupyterhub/data"
c.JupyterHub.db_url = "sqlite:////srv/jupyterhub/data/jupyterhub.sqlite"

# --- Security ---
c.JupyterHub.cookie_secret_file = "/srv/jupyterhub/data/cookie_secret"

# --- Idle culling ---
c.JupyterHub.services = [
    {
        "name": "idle-culler",
        "command": [
            "python3",
            "-m",
            "jupyterhub_idle_culler",
            "--timeout=3600",
        ],
    }
]
c.JupyterHub.load_roles = [
    {
        "name": "idle-culler",
        "scopes": [
            "list:users",
            "read:users:activity",
            "read:servers",
            "delete:servers",
        ],
        "services": ["idle-culler"],
    }
]
