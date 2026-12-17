# The lab's MLflow image, built on this server by install-mlflow.sh: the official
# MLflow image plus the PostgreSQL driver (backend store) and boto3 (artifacts in
# S3), at the versions in requirements.lock. The official image has neither.
ARG BASE=ghcr.io/mlflow/mlflow:v3.18.1
FROM ${BASE}
COPY requirements.lock /tmp/requirements.lock
RUN pip install --no-cache-dir -r /tmp/requirements.lock && rm /tmp/requirements.lock
WORKDIR /mlflow
# Two workers instead of four: enough for a lab, and half the memory.
CMD ["mlflow", "server", "--host", "0.0.0.0", "--port", "5000", "--workers", "2"]
