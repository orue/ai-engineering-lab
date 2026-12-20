# shellcheck shell=bash
# mongodb: a document database. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034
# cspell:words INITDB Haswell

# Catalog
STACK_STATUS["mongodb"]=available
STACK_NAMES["mongodb"]="MongoDB"
STACK_DESCRIPTIONS["mongodb"]="Document database (use Compass or mongosh to browse it)"
STACK_RAM_MB["mongodb"]=1000
STACK_PHASE["mongodb"]="1-database"
STACK_ROLE["mongodb"]=data
STACK_SKILLS["mongodb"]="document-database,nosql"
STACK_CLOUD_EQUIV["mongodb"]="DocumentDB"
STACK_DOCS_URL["mongodb"]="https://www.mongodb.com/docs/"
STACK_SUMMARY["mongodb"]="MongoDB, a document database."

# What gets installed
STACK_SERVICES["mongodb"]="ailab-mongodb.service"
STACK_QUADLETS["mongodb"]="ailab-mongodb.container,ailab-mongodb-data.volume,ailab-mongodb.network"
STACK_VOLUMES["mongodb"]="ailab-mongodb-data"
# Networks the stack owns (its compose files' non-external "name:" values; never ailab-net).
STACK_NETWORKS["mongodb"]="ailab-mongodb"
STACK_IMAGES["mongodb"]="docker.io/library/mongo:9.0.9"
STACK_SCRIPTS["mongodb"]="install-mongodb.sh"
STACK_CONFIG_FILES["mongodb"]="mongodb.env"
SERVICE_INFO["ailab-mongodb.service"]="MongoDB:27017:tcp"
SERVICE_UFW_PORTS["ailab-mongodb.service"]="27017/tcp"

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["mongodb"]=512
STACK_MIN_CPU["mongodb"]=1
STACK_DISK_GB["mongodb"]=5
STACK_ARCH["mongodb"]=both
STACK_GPU["mongodb"]=none

# Notebooks and pipelines on another server reach it on 27017.
CROSS_CALLS+=("jupyter mongodb 27017" "pipelines mongodb 27017")

# mongodb.env, in <dir>: the root user and password from .env. MongoDB reads
# them only when it starts on an empty volume; changing them later in .env
# doesn't change the user. Kept out of the container's environment file so
# MongoDB sees no other secret.
write_mongodb_env() {
    local f="$1/mongodb.env"
    env_has MONGO_INITDB_ROOT_PASSWORD || { : > "$f"; return 0; }  # not set up yet: install-mongodb.sh does it
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        echo "MONGO_INITDB_ROOT_USERNAME=$(get_env_value MONGO_INITDB_ROOT_USERNAME 2>/dev/null || echo admin)"
        echo "MONGO_INITDB_ROOT_PASSWORD=$(get_env_value MONGO_INITDB_ROOT_PASSWORD)"
    } > "$f.new"
    chmod 600 "$f.new"
    mv -f "$f.new" "$f"
}

# Whether this CPU can run MongoDB 5.0 and later: AVX on x86_64, ARMv8.2-A on
# arm64. Without them mongod dies with "Illegal instruction". On arm64 only an
# ARMv8.0 core (no "atomics", like the Raspberry Pi 4) is caught: the flags
# don't show 8.1 and 8.2 apart. Prints the reason and returns 1 when it can't.
mongodb_cpu_ok() {
    local flags
    flags=$(grep -m1 -E '^(flags|Features)' "${_SCAN_ROOT:-}/proc/cpuinfo" 2>/dev/null || true)
    [ -n "$flags" ] || return 0  # can't tell: let it try
    case "$(uname -m 2>/dev/null)" in
        x86_64)
            grep -qw avx <<< "$flags" && return 0
            echo "This CPU has no AVX, which MongoDB needs on x86_64 (Intel Haswell or AMD Bulldozer and later)." ;;
        aarch64|arm64)
            grep -qw atomics <<< "$flags" && return 0
            echo "MongoDB needs an ARMv8.2-A CPU or later; this one is ARMv8.0 (like a Raspberry Pi 4)." ;;
        *) return 0 ;;
    esac
    return 1
}
