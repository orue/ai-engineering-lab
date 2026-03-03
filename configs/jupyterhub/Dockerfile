FROM docker.io/library/python:3.14-slim

# Install system dependencies (Node.js for configurable-http-proxy)
RUN apt-get update && apt-get install -y --no-install-recommends \
    nodejs \
    npm \
    && rm -rf /var/lib/apt/lists/*

# Install configurable-http-proxy (required by JupyterHub)
RUN npm install -g configurable-http-proxy

# Install JupyterHub, JupyterLab, and extensions
RUN pip install --no-cache-dir \
    jupyterhub \
    jupyterlab \
    notebook \
    jupyterhub-idle-culler \
    catppuccin-jupyterlab

# Set Catppuccin Macchiato as the default JupyterLab theme
RUN LABDIR=$(python3 -c "import jupyterlab; import os; print(os.path.dirname(jupyterlab.__file__))") && \
    mkdir -p "$LABDIR/static/lab" && \
    echo '{ "@jupyterlab/apputils-extension:themes": { "theme": "Catppuccin Macchiato" } }' \
    > "$LABDIR/static/lab/overrides.json"

WORKDIR /srv/jupyterhub
EXPOSE 8000

CMD ["jupyterhub", "-f", "/srv/jupyterhub/jupyterhub_config.py"]
