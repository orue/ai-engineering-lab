"""JupyterHub configuration for homelab deployment — no real authentication."""

c = get_config()  # noqa: F821

# --- Authenticator ---
# DummyAuthenticator accepts any username/password (no validation)
# Suitable for LAN-only homelab environments
c.JupyterHub.authenticator_class = "dummy"
# Allow all users to login
c.Authenticator.allow_all = True
# Auto-create users if they don't exist
c.DummyAuthenticator.auto_login = True

# --- Spawner ---
c.JupyterHub.spawner_class = "simple"
c.Spawner.default_url = "/lab"
c.Spawner.notebook_dir = "~"
# Create users dynamically as needed by the spawner
c.LocalProcessSpawner.make_default_user = True

# --- Networking ---
c.JupyterHub.ip = "0.0.0.0"
c.JupyterHub.port = 8000
c.JupyterHub.bind_url = "http://0.0.0.0:8000"

# --- Data persistence ---
c.JupyterHub.db_url = "sqlite:////srv/jupyterhub/data/jupyterhub.sqlite"

# --- Security ---
c.JupyterHub.cookie_secret_file = "/srv/jupyterhub/data/cookie_secret"
# Trust LAN traffic — suppresses the "unsecured HTTP" warning
c.JupyterHub.trusted_downstream_ips = ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"]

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
