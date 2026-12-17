# shellcheck shell=bash
# streaming: in the catalog, no installer yet. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034

# Catalog
STACK_STATUS["streaming"]=planned
STACK_NAMES["streaming"]="Streaming (Kafka + Debezium)"
STACK_TIER["streaming"]=optional
STACK_RAM_MB["streaming"]=4000
STACK_PHASE["streaming"]="4-streaming"
STACK_DEPENDS["streaming"]="postgres"
STACK_ROLE["streaming"]=data
STACK_SKILLS["streaming"]="kafka,cdc,stream-processing"
STACK_CLOUD_EQUIV["streaming"]="MSK + DMS"
STACK_DOCS_URL["streaming"]="https://kafka.apache.org/documentation/"
STACK_SUMMARY["streaming"]="Kafka 4 in KRaft mode, Kafka Connect with Debezium, and Kafka UI."

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["streaming"]=3072
STACK_MIN_CPU["streaming"]=2
STACK_DISK_GB["streaming"]=10
STACK_ARCH["streaming"]=both
STACK_GPU["streaming"]=none
