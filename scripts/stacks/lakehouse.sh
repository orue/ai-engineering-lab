# shellcheck shell=bash
# lakehouse: Iceberg tables in object storage, with Lakekeeper as the REST
# catalog (its own database in PostgreSQL) and Trino for SQL.
# Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034
# cspell:words lakekeeper trino

# Catalog
STACK_STATUS["lakehouse"]=available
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
STACK_WEB_UI["lakehouse"]="ailab-lakekeeper.service,ailab-trino.service"
STACK_S3_TESTED["lakehouse"]="garage"

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["lakehouse"]=12288
STACK_MIN_CPU["lakehouse"]=4
STACK_DISK_GB["lakehouse"]=20
STACK_ARCH["lakehouse"]=both
STACK_GPU["lakehouse"]=none

# Install
STACK_DESCRIPTIONS["lakehouse"]="Iceberg tables in object storage: Lakekeeper catalog and Trino SQL"
STACK_SERVICES["lakehouse"]="ailab-lakekeeper.service,ailab-trino.service"
STACK_QUADLETS["lakehouse"]="ailab-lakekeeper.container,ailab-lakekeeper-migrate.container,ailab-trino.container,ailab-trino-data.volume,ailab-lakehouse.network"
# Runs Lakekeeper's database migration before every start of Lakekeeper, then
# exits. Not a service: health and the menu would show it as stopped.
STACK_OPTIONAL_CONTAINERS["lakehouse"]="ailab-lakekeeper-migrate"
STACK_VOLUMES["lakehouse"]="ailab-trino-data"
STACK_IMAGES["lakehouse"]="quay.io/lakekeeper/catalog:v0.15.3,docker.io/trinodb/trino:484"
STACK_SCRIPTS["lakehouse"]="install-lakehouse.sh"
STACK_CONFIG_FILES["lakehouse"]="lakekeeper.env,lakehouse-s3.env,lakehouse-trino.properties"
SERVICE_INFO["ailab-lakekeeper.service"]="Lakekeeper:8181:http"
SERVICE_INFO["ailab-trino.service"]="Trino:8082:http"
SERVICE_UFW_PORTS["ailab-lakekeeper.service"]="8181/tcp"
SERVICE_UFW_PORTS["ailab-trino.service"]="8082/tcp"

# Lakekeeper keeps the catalog in PostgreSQL; Lakekeeper and Trino read and
# write the tables in object storage. Notebooks and DAGs use the catalog and
# Trino.
CROSS_CALLS+=("lakehouse postgres 5432" "lakehouse object-storage 3900"
    "jupyter lakehouse 8181" "jupyter lakehouse 8082" "pipelines lakehouse 8181" "pipelines lakehouse 8082")

# The warehouse's name in Lakekeeper, and the folder in the bucket it keeps
# its tables under.
LAKEHOUSE_WAREHOUSE=lakehouse
LAKEHOUSE_KEY_PREFIX=lakekeeper

# lakekeeper.env and lakehouse-s3.env, in <dir>: the settings made from .env on
# every install and update (the shipped files are empty templates). Read by
# the runtimes as environment files, never sourced, and never mounted, so
# they stay private to the lab user.
#   lakekeeper.env     Lakekeeper's database and the key it encrypts the
#                      warehouse's S3 key with
#   lakehouse-s3.env   the S3 key and endpoint, for Trino (and Spark)
write_lakehouse_env() {
    local dir="$1" g=get_env_value pg url style
    if ! env_has LAKEKEEPER_DB_PASSWORD; then  # install-lakehouse.sh sets it up
        : > "$dir/lakekeeper.env"
        : > "$dir/lakehouse-s3.env"
        return 0
    fi
    load_config 2>/dev/null || true
    pg=$(lab_endpoint postgres ailab-postgres 5432 5432)
    url="postgresql://lakekeeper:$($g LAKEKEEPER_DB_PASSWORD)@${pg}/lakekeeper"
    style=$($g S3_URL_STYLE 2>/dev/null || true)
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        echo "LAKEKEEPER__PG_DATABASE_URL_READ=$url"
        echo "LAKEKEEPER__PG_DATABASE_URL_WRITE=$url"
        echo "LAKEKEEPER__PG_ENCRYPTION_KEY=$($g LAKEKEEPER_ENCRYPTION_KEY 2>/dev/null || true)"
    } > "$dir/lakekeeper.env.new"
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        # The AWS_* names are the ones the AWS SDKs read by themselves.
        echo "AWS_ACCESS_KEY_ID=$($g S3_ACCESS_KEY_ID 2>/dev/null || true)"
        echo "AWS_SECRET_ACCESS_KEY=$($g S3_SECRET_ACCESS_KEY 2>/dev/null || true)"
        echo "AWS_REGION=$($g S3_REGION 2>/dev/null || echo garage)"
        echo "S3_ENDPOINT=$($g S3_ENDPOINT 2>/dev/null || true)"
        echo "S3_PATH_STYLE=$([ "$style" = vhost ] && echo false || echo true)"
    } > "$dir/lakehouse-s3.env.new"
    chmod 600 "$dir/lakekeeper.env.new" "$dir/lakehouse-s3.env.new"
    mv -f "$dir/lakekeeper.env.new" "$dir/lakekeeper.env"
    mv -f "$dir/lakehouse-s3.env.new" "$dir/lakehouse-s3.env"
}
