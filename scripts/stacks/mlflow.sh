# shellcheck shell=bash
# mlflow: in the catalog, no installer yet. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034

# Catalog
STACK_STATUS["mlflow"]=planned
STACK_NAMES["mlflow"]="MLflow"
STACK_TIER["mlflow"]=optional
STACK_RAM_MB["mlflow"]=1000
STACK_PHASE["mlflow"]="6-mlops"
STACK_DEPENDS["mlflow"]="postgres,object-storage"
STACK_ROLE["mlflow"]=ai
STACK_SKILLS["mlflow"]="experiment-tracking,model-registry"
STACK_CLOUD_EQUIV["mlflow"]="SageMaker / Vertex AI"
STACK_DOCS_URL["mlflow"]="https://mlflow.org/docs/latest/"
STACK_SUMMARY["mlflow"]="MLflow tracking server and model registry."

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["mlflow"]=512
STACK_MIN_CPU["mlflow"]=1
STACK_DISK_GB["mlflow"]=5
STACK_ARCH["mlflow"]=both
STACK_GPU["mlflow"]=none
