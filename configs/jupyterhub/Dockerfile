FROM docker.io/jupyterhub/jupyterhub:5

# Install Python 3.14 from source
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    libssl-dev \
    zlib1g-dev \
    libbz2-dev \
    libreadline-dev \
    libsqlite3-dev \
    libncursesw5-dev \
    libxml2-dev \
    libxmlsec1-dev \
    libffi-dev \
    liblzma-dev \
    wget \
    ca-certificates \
    && wget https://www.python.org/ftp/python/3.14.0/Python-3.14.0a4.tgz \
    && tar xzf Python-3.14.0a4.tgz \
    && cd Python-3.14.0a4 \
    && ./configure --enable-optimizations --prefix=/opt/python3.14 \
    && make -j$(nproc) \
    && make install \
    && cd / && rm -rf Python-3.14.0a4* \
    && /opt/python3.14/bin/python3.14 -m ensurepip \
    && /opt/python3.14/bin/pip3.14 install ipykernel \
    && /opt/python3.14/bin/python3.14 -m ipykernel install --name python3.14 --display-name "Python 3.14"

# Install R 4.5.2 and IRkernel
RUN apt-get install -y --no-install-recommends \
    r-base=4.5* \
    r-base-dev=4.5* \
    libcurl4-openssl-dev \
    libzmq3-dev \
    && R -e "install.packages(c('IRkernel'), repos='https://cran.r-project.org')" \
    && R -e "IRkernel::installspec(user = FALSE)" \
    || { \
    # Fallback: add CRAN repo for R 4.5 if not in default repos
    wget -qO- https://cloud.r-project.org/bin/linux/ubuntu/marutter_pubkey.asc | tee /etc/apt/trusted.gpg.d/cran_ubuntu_key.asc && \
    echo "deb https://cloud.r-project.org/bin/linux/ubuntu noble-cran40/" > /etc/apt/sources.list.d/cran.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends r-base r-base-dev && \
    R -e "install.packages(c('IRkernel'), repos='https://cran.r-project.org')" && \
    R -e "IRkernel::installspec(user = FALSE)"; \
    }

# Install JupyterLab, notebook, and Catppuccin theme
RUN pip install --no-cache-dir \
    jupyterlab \
    notebook \
    jupyterhub-nativeauthenticator \
    catppuccin-jupyterlab

# Clean up
RUN apt-get clean && rm -rf /var/lib/apt/lists/*

# Set Catppuccin Macchiato as default JupyterLab theme
RUN LABDIR=$(python3 -c "import jupyterlab; import os; print(os.path.dirname(jupyterlab.__file__))") && \
    mkdir -p "$LABDIR/static/lab" && \
    echo '{ "@jupyterlab/apputils-extension:themes": { "theme": "Catppuccin Macchiato" } }' \
    > "$LABDIR/static/lab/overrides.json"

# Copy JupyterHub config
COPY jupyterhub_config.py /srv/jupyterhub/jupyterhub_config.py

WORKDIR /srv/jupyterhub
EXPOSE 8000

CMD ["jupyterhub", "-f", "/srv/jupyterhub/jupyterhub_config.py"]
