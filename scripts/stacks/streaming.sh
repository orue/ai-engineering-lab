# shellcheck shell=bash
# streaming: Kafka 4 (KRaft), Kafka Connect with Debezium, and Kafka UI.
# Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034
# cspell:words kafbat debezium

# Catalog
STACK_STATUS["streaming"]=available
STACK_NAMES["streaming"]="Streaming (Kafka + Debezium)"
STACK_RAM_MB["streaming"]=4000
STACK_PHASE["streaming"]="4-streaming"
STACK_DEPENDS["streaming"]="postgres"
STACK_ROLE["streaming"]=data
STACK_SKILLS["streaming"]="kafka,cdc,stream-processing"
STACK_CLOUD_EQUIV["streaming"]="MSK + DMS"
STACK_DOCS_URL["streaming"]="https://kafka.apache.org/documentation/"
STACK_SUMMARY["streaming"]="Kafka 4 in KRaft mode, Kafka Connect with Debezium, and Kafka UI."
STACK_WEB_UI["streaming"]="ailab-kafka-ui.service"

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["streaming"]=3072
STACK_MIN_CPU["streaming"]=2
STACK_DISK_GB["streaming"]=10
STACK_ARCH["streaming"]=both
STACK_GPU["streaming"]=none

# Install
STACK_DESCRIPTIONS["streaming"]="Kafka, and change data capture from PostgreSQL with Debezium"
STACK_SERVICES["streaming"]="ailab-kafka.service,ailab-kafka-connect.service,ailab-kafka-ui.service"
STACK_QUADLETS["streaming"]="ailab-kafka.container,ailab-kafka-connect.container,ailab-kafka-ui.container,ailab-kafka-data.volume,ailab-streaming.network"
STACK_VOLUMES["streaming"]="ailab-kafka-data"
# Networks the stack owns (its compose files' non-external "name:" values; never ailab-net).
STACK_NETWORKS["streaming"]="ailab-streaming"
STACK_IMAGES["streaming"]="docker.io/apache/kafka:4.4.0,quay.io/debezium/connect:3.7.1.Final,ghcr.io/kafbat/kafka-ui:v1.5.1"
STACK_SCRIPTS["streaming"]="install-streaming.sh"
STACK_CONFIG_FILES["streaming"]="kafka.env,kafka-ui.env"
SERVICE_INFO["ailab-kafka.service"]="Kafka:9092:tcp"
SERVICE_INFO["ailab-kafka-connect.service"]="Kafka Connect:8083:http"
SERVICE_INFO["ailab-kafka-ui.service"]="Kafka UI:8086:http"
SERVICE_UFW_PORTS["ailab-kafka.service"]="9092/tcp"
SERVICE_UFW_PORTS["ailab-kafka-connect.service"]="8083/tcp"
SERVICE_UFW_PORTS["ailab-kafka-ui.service"]="8086/tcp"

# Debezium reads PostgreSQL; notebooks and DAGs produce and consume.
CROSS_CALLS+=("streaming postgres 5432" "jupyter streaming 9092" "pipelines streaming 9092")

# The address Kafka gives clients outside the containers: KAFKA_ADVERTISED_HOST
# in .env, else the one address ports are published on, else this server's
# address in the server list, else its first private address. A client
# connects to it after the first contact, so it must be one they can reach.
streaming_advertised_host() {
    local addr
    addr=$(get_env_value KAFKA_ADVERTISED_HOST 2>/dev/null || true)
    [ -z "$addr" ] || { echo "$addr"; return 0; }
    addr=$(publish_address)
    case "$addr" in "" | 0.0.0.0) ;; *) echo "$addr"; return 0 ;; esac
    load_config 2>/dev/null || true
    if [ "${DEPLOYMENT_MODE:-single}" = multi ] && [ -n "${SERVER_ADDR[${THIS_SERVER:-}]:-}" ]; then
        echo "${SERVER_ADDR[$THIS_SERVER]}"
        return 0
    fi
    addr=$(server_profile_get private_ips 2>/dev/null || true)
    addr=${addr%%,*}
    [ -n "$addr" ] || addr=$(hostname -I 2>/dev/null | awk '{print $1}')
    echo "${addr:-localhost}"
}

# The most WAL a replication slot may hold back before PostgreSQL invalidates it
# (max_slot_wal_keep_size): POSTGRES_MAX_SLOT_WAL_KEEP_SIZE in .env, 10GB by
# default. Digits with MB or GB, or -1 for no cap; fails on anything else, so
# nothing unchecked reaches SQL.
streaming_slot_wal_cap() {
    local v
    v=$(get_env_value POSTGRES_MAX_SLOT_WAL_KEEP_SIZE 2>/dev/null || true)
    v=${v:-10GB}
    [[ "$v" =~ ^([0-9]+(MB|GB)|-1)$ ]] || return 1
    echo "$v"
}

# kafka.env and kafka-ui.env, in <dir>: the settings made from .env on every
# install and update (the shipped files are empty templates). Read by the
# runtimes as environment files, never sourced.
write_streaming_env() {
    local dir="$1" host
    env_has KAFKA_UI_PASSWORD || { : > "$dir/kafka.env"; : > "$dir/kafka-ui.env"; return 0; }  # install-streaming.sh sets it up
    host=$(streaming_advertised_host)
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        # Containers use the INTERNAL listener by name; everything else the
        # published port, at an address it can reach.
        echo "KAFKA_ADVERTISED_LISTENERS=INTERNAL://ailab-kafka:29092,EXTERNAL://$host:9092"
    } > "$dir/kafka.env.new"
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        echo "AUTH_TYPE=LOGIN_FORM"
        echo "SPRING_SECURITY_USER_NAME=admin"
        echo "SPRING_SECURITY_USER_PASSWORD=$(get_env_value KAFKA_UI_PASSWORD)"
    } > "$dir/kafka-ui.env.new"
    chmod 600 "$dir/kafka.env.new" "$dir/kafka-ui.env.new"
    mv -f "$dir/kafka.env.new" "$dir/kafka.env"
    mv -f "$dir/kafka-ui.env.new" "$dir/kafka-ui.env"
}
