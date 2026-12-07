# The lab's JupyterLab image, built on this server by install-jupyter.sh.
# With a usable NVIDIA GPU, BASE is the CUDA PyTorch image instead (see
# build_stack_image in scripts/lib-ai-engineering-lab.sh).
ARG BASE=quay.io/jupyter/scipy-notebook:2026-12-03
FROM ${BASE}
COPY requirements.lock /tmp/requirements.lock
RUN pip install --no-cache-dir -r /tmp/requirements.lock
