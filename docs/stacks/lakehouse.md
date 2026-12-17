# Lakehouse

<!-- cspell:words lakekeeper trino pyiceberg pyspark Puno -->

Tables you can query with SQL, kept as files in object storage. The tables are in Apache Iceberg format. Lakekeeper is the catalog that knows where each table is. Trino runs SQL on them, and Spark runs DataFrame jobs. Anything that speaks Iceberg can read the same tables: PyIceberg, DuckDB, Spark, Trino.

**Not verified on a real server.** This page follows the installer and definitions, and a local Docker run, not a run on the lab's server.

Learning this? Read top to bottom. Know the tools already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | optional / 3-lakehouse |
| You learn | Iceberg tables, a REST catalog, SQL and Spark on object storage |
| RAM | up to about 14.5 GB (Lakekeeper 512 MB, Trino 6 GB, Spark 8 GB) |
| Depends on | PostgreSQL, object storage |
| Works with | JupyterLab, Pipelines |
| Cloud equivalent | Glue + EMR + Athena |

Three containers: `ailab-lakekeeper`, `ailab-trino` and `ailab-spark`.

## Install

PostgreSQL and object storage first. Then **Install a stack → Lakehouse**, or:

```bash
./scripts/install-lakehouse.sh
```

It creates a `lakekeeper` database and role in PostgreSQL, adds `LAKEKEEPER_DB_PASSWORD` and `LAKEKEEPER_ENCRYPTION_KEY` to `.env`, and downloads Spark's Iceberg jars (about 120 MB, once). It then starts the three containers and creates a warehouse called `lakehouse` in Lakekeeper. The tables go in the `lakehouse` bucket (`S3_BUCKET_LAKEHOUSE` in `.env`), under `lakekeeper/`.

## Check it

```bash
./scripts/health.sh
```

`ailab-lakekeeper`, `ailab-trino` and `ailab-spark` should be running and healthy.

## Connect

| | Address |
|---|---|
| Lakekeeper (catalog UI) | `http://<server>:8181/ui` |
| Iceberg REST catalog | `http://<server>:8181/catalog`, warehouse `lakehouse` |
| Trino | `http://<server>:8082`, catalog `iceberg`, any user name |
| Spark UI | `http://<server>:8087` |
| Spark Connect | `sc://ailab-spark:15002`, from containers on this server only |

**There's no login.** Anyone who can reach these ports can read, change and drop tables.

## A first table, from JupyterLab

PyIceberg is already in the JupyterLab image. `ailab_storage` gives it the lab's S3 key:

```python
import pyarrow as pa
from pyiceberg.catalog.rest import RestCatalog
import ailab_storage as storage

catalog = RestCatalog(
    "lakehouse",
    uri="http://ailab-lakekeeper:8181/catalog",
    warehouse="lakehouse",
    **storage.iceberg_properties(),
)

catalog.create_namespace_if_not_exists("demo")
trips = pa.table({"id": [1, 2, 3], "city": ["Lima", "Cusco", "Lima"], "km": [12.5, 3.2, 7.0]})
table = catalog.create_table_if_not_exists("demo.trips", schema=trips.schema)
table.append(trips)

table.scan(row_filter="city == 'Lima'").to_pandas()
```

The same table from Trino, in its UI or with `trino` in the container:

```bash
podman exec -it ailab-trino trino     # or: docker exec -it ailab-trino trino
```

```sql
SELECT city, count(*), sum(km) FROM iceberg.demo.trips GROUP BY city;
```

And from Spark. Install the Spark Connect client in a notebook cell, the same version as the server:

```python
%pip install -q pyspark-client==4.1.4
```

```python
from pyspark.sql import SparkSession

spark = SparkSession.builder.remote("sc://ailab-spark:15002").getOrCreate()
spark.sql("INSERT INTO demo.trips VALUES (4, 'Puno', 4.4)")
spark.table("demo.trips").groupBy("city").count().show()
spark.sql("SELECT snapshot_id, operation FROM demo.trips.snapshots").show()
```

Spark's default catalog is the `lakehouse` warehouse, so `demo.trips` needs no prefix. Each write is a new snapshot; Iceberg can read the table as it was at any of them.

`%pip install` is lost when JupyterLab's container is recreated; run the cell again.

## How it fits

- Ports 8181 (Lakekeeper), 8082 (Trino) and 8087 (Spark UI). Spark Connect's 15002 isn't published: it has no login and runs code. Networks `ailab-lakehouse` and `ailab-net`, so the containers reach PostgreSQL and Garage by name, and JupyterLab reaches them as `ailab-lakekeeper`, `ailab-trino` and `ailab-spark`.
- Lakekeeper keeps the catalog (namespaces, tables, where their files are) in the `lakekeeper` database. A short-lived `ailab-lakekeeper-migrate` container updates that database before every start of Lakekeeper, then exits. Under Docker it shows as exited; that's expected.
- Tables are files in the `lakehouse` bucket. Trino, Spark and notebooks read and write them directly with the lab's S3 key. Lakekeeper doesn't hand out keys of its own, because Garage can't make short-lived ones.
- Lakekeeper also holds the S3 key, encrypted with `LAKEKEEPER_ENCRYPTION_KEY`, so it can check storage and delete dropped tables' files. Running the installer again stores the current key, so changing `S3_*` in `.env` takes effect that way.
- Settings are written from `.env` into `lakekeeper.env` and `lakehouse-s3.env` on each install and update. Edit `.env`, not those files. Trino's catalog is `lakehouse-trino.properties`, Spark's settings `lakehouse-spark.conf`.
- Spark runs in local mode, in one container, with 6 GB for the driver. Trino's JVM takes 80% of its 6 GB limit.
- Volumes: `ailab-trino-data` (Trino's working files) and `ailab-spark-jars` (the Iceberg jars). Neither holds your data.
- On another server, notebooks reach Lakekeeper and Trino at `<server>:8181` and `<server>:8082`, but not Spark Connect.

## Back up and remove

The catalog is in the `lakekeeper` database, which is in the PostgreSQL dump. The tables are in the `lakehouse` bucket, in Garage's volumes. Back up both together: a catalog restored without its files, or files without the catalog, don't make tables. Untested restore.

Delete everything removes the containers and volumes, not the `lakekeeper` database or the bucket's contents. Drop the database by hand, and empty `lakekeeper/` in the bucket, if you want them gone.

## When it breaks

| Problem | Fix |
|---|---|
| "Lakekeeper didn't start" | `journalctl --user -u ailab-lakekeeper-migrate.service -u ailab-lakekeeper.service`, or `docker logs ailab-lakekeeper-migrate` and `docker logs ailab-lakekeeper` |
| "Lakekeeper refused the storage settings" | The S3 key or bucket. Check `S3_*` in `.env`; the message says what failed |
| "Couldn't fetch Spark's Iceberg jars" | The server needs to reach `repo1.maven.org`. A checksum mismatch means the download was altered: don't work around it |
| Trino or Spark: "Invalid payload signature" | `lakehouse-s3.env` is from an older install. Run the installer again |
| `Table does not exist` in Spark | Spark's names are `<namespace>.<table>` in the `lakehouse` catalog; check with `SHOW NAMESPACES` |
| A notebook can't reach `ailab-spark` | JupyterLab must be on this server; Spark Connect isn't published |

## For production

Plain HTTP and no login on any of the three. Lakekeeper supports OpenID Connect and Trino supports password and OAuth logins, but the lab sets up neither. Put them behind a proxy with authentication before anyone outside your LAN can reach them. See [Known limits](../guides/production-limits.md).
