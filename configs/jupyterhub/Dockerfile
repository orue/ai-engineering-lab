FROM docker.io/library/python:3.14-slim

# Install system dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    git \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Install JupyterLab and extensions
RUN pip install --no-cache-dir \
    jupyterlab \
    catppuccin-jupyterlab

# Set Catppuccin Macchiato theme as default
RUN LABDIR=$(python3 -c "import jupyterlab; import os; print(os.path.dirname(jupyterlab.__file__))") && \
    mkdir -p "$LABDIR/static/lab" && \
    echo '{ "@jupyterlab/apputils-extension:themes": { "theme": "Catppuccin Macchiato" } }' \
    > "$LABDIR/static/lab/overrides.json"

# Create workspace directory
RUN mkdir -p /workspace && chmod 777 /workspace

WORKDIR /workspace
EXPOSE 8000

# Start JupyterLab with token authentication
CMD ["jupyter", "lab", "--ip=0.0.0.0", "--port=8000", "--no-browser", "--allow-root"]
