# Python Backend Container

A general-purpose Python application server that auto-detects and runs FastAPI, Flask, or Django projects. It runs on Podman as a rootless systemd service, publishing port **8100** on the host.

## How It Works

The container mounts the `python-app` volume at `/app` and uses auto-detection to determine how to start your application:

| File detected | Framework | Command |
|---------------|-----------|---------|
| `main.py` | FastAPI | `uvicorn main:app --host 0.0.0.0 --port 8000` |
| `app.py` | Flask | `flask --app app run --host 0.0.0.0 --port 8000` |
| `manage.py` | Django | `python manage.py runserver 0.0.0.0:8000` |
| *(none)* | — | `python -m http.server 8000` |

If a `requirements.txt` is present, dependencies are installed automatically on each container start.

## Quick Start

### 1. Install the stack

```bash
./scripts/install-python.sh
```

### 2. Find the volume mount point

```bash
APPDIR=$(podman volume inspect python-app --format '{{.Mountpoint}}')
```

### 3. Deploy the sample FastAPI app

```bash
cp examples/python-fastapi/main.py "$APPDIR/"
cp examples/python-fastapi/requirements.txt "$APPDIR/"
systemctl --user restart python.service
```

### 4. Verify

```bash
curl http://localhost:8100/
# {"message":"Welcome to the Homelab Python Backend"}

curl http://localhost:8100/health
# {"status":"ok"}
```

## Development Workflow

### Copying code into the container

```bash
APPDIR=$(podman volume inspect python-app --format '{{.Mountpoint}}')

# Copy your project files
cp -r ~/my-project/* "$APPDIR/"

# Restart to pick up changes
systemctl --user restart python.service
```

### Viewing logs

```bash
# Follow logs in real time
journalctl --user -u python.service -f

# Last 50 lines
journalctl --user -u python.service --no-pager -n 50
```

### Restarting

```bash
systemctl --user restart python.service
```

### Checking status

```bash
systemctl --user status python.service
```

## Framework Guides

### FastAPI

Place `main.py` and `requirements.txt` in the volume root:

```
/app/
├── main.py            # Must define `app = FastAPI()`
├── requirements.txt
└── ...
```

The container installs `uvicorn` and `fastapi` automatically. See [examples/python-fastapi/](../examples/python-fastapi/) for a working example.

### Flask

Use `app.py` as the entry point:

```
/app/
├── app.py             # Must define `app = Flask(__name__)`
├── requirements.txt
└── ...
```

### Django

Use the standard Django layout with `manage.py`:

```
/app/
├── manage.py
├── myproject/
│   ├── settings.py
│   ├── urls.py
│   └── wsgi.py
└── requirements.txt
```

Set `ALLOWED_HOSTS = ["*"]` in `settings.py` for development, or restrict to your host IP for production.

## Connecting to Other Stacks

The Python container runs on its own Podman network (`python`). To reach databases running in other stacks, connect through the host-published ports.

> **Same server vs cross-server:** `host.containers.internal` only resolves to the **same host**. If your databases run on a different server, use the `POSTGRES_HOST`, `MONGO_HOST`, and `OLLAMA_HOST` environment variables from your `.env` file. The setup wizard (`./scripts/install.sh --setup`) configures these automatically. See [MULTI-SERVER.md](MULTI-SERVER.md) for details.

### PostgreSQL

```python
import os

# Same server: host.containers.internal
# Cross-server: uses POSTGRES_HOST from .env (e.g., 10.0.0.x)
db_host = os.environ.get("POSTGRES_HOST", "host.containers.internal")
DATABASE_URL = f"postgresql://postgres:yourpassword@{db_host}:5432/mydb"
```

Add `psycopg2-binary` (or `asyncpg`) to your `requirements.txt`.

### MongoDB

```python
import os

mongo_host = os.environ.get("MONGO_HOST", "host.containers.internal")
MONGO_URL = f"mongodb://admin:yourpassword@{mongo_host}:27017/"
```

Add `pymongo` (or `motor` for async) to your `requirements.txt`.

### Ollama (LLM)

```python
import os
import requests

ollama_host = os.environ.get("OLLAMA_HOST", "host.containers.internal")
response = requests.post(
    f"http://{ollama_host}:11434/api/generate",
    json={"model": "llama3.2", "prompt": "Hello!"},
)
```

## Troubleshooting

### Port 8100 already in use

```bash
ss -tlnp | grep 8100
# Stop the conflicting process, then restart
systemctl --user restart python.service
```

### Dependency install failures

Check the container logs for pip errors:

```bash
journalctl --user -u python.service --no-pager -n 100 | grep -i error
```

Common fixes:
- Ensure `requirements.txt` has no typos in package names
- Pin versions if the latest release is broken (e.g., `fastapi==0.115.0`)
- Some packages need system libraries — add an `apt-get install` step by customizing the container image

### Container starts but app is not reachable

1. Confirm the service is running: `systemctl --user status python.service`
2. Check that the correct entry file exists (`main.py`, `app.py`, or `manage.py`)
3. Review logs for Python exceptions: `journalctl --user -u python.service -f`

### Changes not reflected after restart

Make sure you are copying files to the correct volume mount point:

```bash
podman volume inspect python-app --format '{{.Mountpoint}}'
```
