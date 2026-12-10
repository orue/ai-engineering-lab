# The lab's Airflow image, built on this server by install-pipelines.sh: Airflow
# plus dbt Core (PostgreSQL adapter), dlt and Cosmos at the versions in
# requirements.lock.
ARG BASE=docker.io/apache/airflow:3.3.2
FROM ${BASE}
COPY requirements.lock /tmp/requirements.lock
RUN pip install --no-cache-dir -r /tmp/requirements.lock
COPY --chmod=755 ailab-api /usr/local/bin/ailab-api
