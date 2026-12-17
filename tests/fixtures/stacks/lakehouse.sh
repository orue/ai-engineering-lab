# shellcheck shell=bash
# lakehouse: in the catalog, no installer yet. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034

# Catalog
STACK_STATUS["lakehouse"]=planned
STACK_NAMES["lakehouse"]="Lakehouse (Lakekeeper, Spark, Trino)"
STACK_TIER["lakehouse"]=optional
STACK_RAM_MB["lakehouse"]=16000
STACK_PHASE["lakehouse"]="3-lakehouse"
STACK_DEPENDS["lakehouse"]="postgres,object-storage"
STACK_ROLE["lakehouse"]=data
STACK_SKILLS["lakehouse"]="iceberg,spark,trino,catalog"
STACK_CLOUD_EQUIV["lakehouse"]="Glue + EMR + Athena"
STACK_DOCS_URL["lakehouse"]="https://iceberg.apache.org/docs/latest/"
STACK_SUMMARY["lakehouse"]="An Iceberg lakehouse: Lakekeeper catalog, Spark and Trino."

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["lakehouse"]=12288
STACK_MIN_CPU["lakehouse"]=4
STACK_DISK_GB["lakehouse"]=20
STACK_ARCH["lakehouse"]=both
STACK_GPU["lakehouse"]=none
