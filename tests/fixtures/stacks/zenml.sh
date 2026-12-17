# shellcheck shell=bash
# zenml: in the catalog, no installer yet. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034

# Catalog
STACK_STATUS["zenml"]=planned
STACK_NAMES["zenml"]="ZenML"
STACK_TIER["zenml"]=optional
STACK_RAM_MB["zenml"]=1000
STACK_PHASE["zenml"]="6-mlops"
STACK_ROLE["zenml"]=ai
STACK_SKILLS["zenml"]="ml-pipelines,mlops"
STACK_CLOUD_EQUIV["zenml"]="SageMaker Pipelines"
STACK_DOCS_URL["zenml"]="https://docs.zenml.io/"
STACK_SUMMARY["zenml"]="A ZenML server for ML pipelines."

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["zenml"]=512
STACK_MIN_CPU["zenml"]=1
STACK_DISK_GB["zenml"]=3
STACK_ARCH["zenml"]=both
STACK_GPU["zenml"]=none
