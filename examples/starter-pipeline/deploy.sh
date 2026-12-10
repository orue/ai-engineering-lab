#!/usr/bin/env bash
# Copy the starter DAG and dbt project into the Airflow DAGs volume and the
# notebook into JupyterLab, and pull the
# embedding model LiteLLM serves as "embed". Run it on the server that has the
# pipelines stack. Safe to run again.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$HERE/../.." && pwd)"
source "$PROJECT_DIR/scripts/lib-ai-engineering-lab.sh"

require_runtime
if ! engine volume inspect ailab-airflow-dags &>/dev/null; then
    ui_error "The pipelines stack isn't installed here (./scripts/install-pipelines.sh)."
    exit 1
fi

echo "Copying the DAG into ailab-airflow-dags..."
tar -C "$HERE/dags" -cf - . \
    | engine run --rm -i --user root -v ailab-airflow-dags:/dags:Z "$HELPER_IMAGE" \
        sh -c 'tar -x -C /dags && chown -R 50000:0 /dags'

if [ "$(service_state ailab-ollama.service)" = running ]; then
    model=nomic-embed-text:v1.5
    if engine exec ailab-ollama ollama list 2>/dev/null | grep -q "^nomic-embed-text"; then
        echo "Embedding model $model is already there."
    else
        echo "Pulling the embedding model $model (about 270 MB, one time)..."
        engine exec ailab-ollama ollama pull "$model"
    fi
else
    ui_warning "Ollama isn't running here: the embed step needs the 'embed' model from LiteLLM."
fi

# The notebook goes into JupyterLab's work folder. A copy that is already there
# is kept, so your edits survive a second run.
if engine volume inspect ailab-jupyter-work &>/dev/null; then
    echo "Copying the notebook into JupyterLab (work/starter-pipeline/)..."
    volume_write_file ailab-jupyter-work starter-pipeline/ask.ipynb --if-missing < "$HERE/notebooks/ask.ipynb"
    engine run --rm --user root -v ailab-jupyter-work:/v:Z "$HELPER_IMAGE" chown -R 1000:100 /v/starter-pipeline
    # A JupyterLab started before the pipelines stack doesn't have LAB_DB_PASSWORD yet.
    if [ "$(service_state ailab-jupyter.service)" = running ] \
        && ! engine exec ailab-jupyter printenv LAB_DB_PASSWORD >/dev/null 2>&1; then
        ui_warning "Restart JupyterLab so it reads the lab database password: ./scripts/install-jupyter.sh"
    fi
else
    ui_warning "JupyterLab isn't installed here; the notebook wasn't copied."
fi

ui_success "Deployed. Open Airflow, unpause and trigger 'starter_pipeline' (about a minute)."
