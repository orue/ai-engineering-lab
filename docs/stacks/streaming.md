# Streaming (Kafka + Debezium)

<!-- cspell:words debezium kcat pgoutput kafbat -->

Kafka holds streams of events in topics. Debezium, running in Kafka Connect, turns every insert, update and delete in a PostgreSQL table into an event on a topic (change data capture). Kafka UI shows the topics, messages and connectors in a browser.

**Not verified on a real server.** Kafka, Connect, Kafka UI and PostgreSQL were run together under Docker on a development machine, and a Debezium change event was read from a topic. The installer and the Podman quadlets haven't been run.

| | |
|---|---|
| Tier / phase | optional / 4-streaming |
| You learn | Kafka, change data capture, stream processing |
| RAM | about 4 GB |
| Depends on | PostgreSQL |
| Works with | JupyterLab, Pipelines (as producers and consumers) |
| Cloud equivalent | MSK + DMS |

Three containers: `ailab-kafka`, `ailab-kafka-connect` and `ailab-kafka-ui`.

## Install

PostgreSQL first. Then **Install a stack → Streaming**, or:

```bash
./scripts/install-streaming.sh
```

It generates `DEBEZIUM_DB_PASSWORD` and `KAFKA_UI_PASSWORD` in `.env`, creates a `debezium` role in PostgreSQL that may read the write-ahead log, caps the WAL a replication slot may keep (below), and starts the three containers.

**PostgreSQL needs `wal_level=logical`**, and changing it takes a restart. New installs have it. On a server where PostgreSQL was installed earlier, the installer offers to restart PostgreSQL (by running `./scripts/install-postgres.sh` again); **Update All** in `./scripts/update.sh` does it too. Apps using PostgreSQL lose their connections for a few seconds.

## Check it

```bash
./scripts/health.sh
```

All three should be running and healthy. Then open Kafka UI and log in.

## Connect

| What | From containers on this server | From anywhere else |
|---|---|---|
| Kafka | `ailab-kafka:29092` | `<server>:9092` |
| Kafka Connect (REST) | `http://ailab-kafka-connect:8083` | `http://<server>:8083` |
| Kafka UI | | `http://<server>:8086`, user `admin`, `KAFKA_UI_PASSWORD` from `.env` |

A Kafka client first connects to the address you give it, then to the one Kafka sends back. For outside clients that's `KAFKA_ADVERTISED_HOST` in `.env` if set, otherwise the address ports are published on, otherwise this server's address. The installer prints it. If your computers know the server by another name, set `KAFKA_ADVERTISED_HOST` and run the installer again.

Containers use port 29092 by name, which only works on `ailab-net`. Port 9092 is for everything else.

## Capture a table

An example with a `customers` table in `ai_engineering_lab` (`POSTGRES_DB` in `.env`). Open `psql` as the superuser:

```bash
podman exec -it ailab-postgres psql -U postgres -d ai_engineering_lab
```

(`docker exec` under Docker.) Let `debezium` read the table, and publish the table's changes:

```sql
CREATE TABLE customers (id serial PRIMARY KEY, name text NOT NULL, email text);
GRANT SELECT ON customers TO debezium;
CREATE PUBLICATION ailab_customers FOR TABLE customers;
```

Then register a connector with Kafka Connect, on the server:

```bash
curl -s -X POST -H 'Content-Type: application/json' http://localhost:8083/connectors -d '{
  "name": "customers",
  "config": {
    "connector.class": "io.debezium.connector.postgresql.PostgresConnector",
    "database.hostname": "ailab-postgres",
    "database.port": "5432",
    "database.user": "debezium",
    "database.password": "<DEBEZIUM_DB_PASSWORD from .env>",
    "database.dbname": "ai_engineering_lab",
    "topic.prefix": "lab",
    "plugin.name": "pgoutput",
    "publication.name": "ailab_customers",
    "publication.autocreate.mode": "disabled",
    "slot.name": "customers",
    "table.include.list": "public.customers"
  }
}'
```

PostgreSQL on another server: use its address as `database.hostname`. Check it's running:

```bash
curl -s http://localhost:8083/connectors/customers/status
```

Insert or change a row, and the event shows up on topic `lab.public.customers` (prefix, schema, table). Watch it in Kafka UI, or in the Kafka container (`docker exec` under Docker):

```bash
podman exec -e KAFKA_HEAP_OPTS=-Xmx256m ailab-kafka /opt/kafka/bin/kafka-console-consumer.sh \
  --bootstrap-server ailab-kafka:29092 --topic lab.public.customers --from-beginning
```

Each event has `op` (`r` for the first snapshot, `c` insert, `u` update, `d` delete) and the row in `after`. To get the old row in `before` too, run `ALTER TABLE customers REPLICA IDENTITY FULL`.

## Replication slots and disk space

Each connector holds a replication slot in PostgreSQL, and **PostgreSQL keeps the WAL a slot hasn't read**. If a connector stops, or is deleted, the slot stays and WAL grows.

So the installer caps it: a slot may hold back at most **10 GB** of WAL (`max_slot_wal_keep_size`). Change it with `POSTGRES_MAX_SLOT_WAL_KEEP_SIZE` in `.env` (digits with `MB` or `GB`, or `-1` for no cap), then run the installer again. It takes effect without restarting PostgreSQL. A value in any other form is refused, and the cap is left as it was.

When a slot hits the cap, PostgreSQL invalidates it (`wal_status` becomes `lost`) and frees the WAL. Its connector fails: the changes it missed are gone, and it can't resume. To recover, start it over with a fresh snapshot of the tables:

```bash
curl -s -X DELETE http://localhost:8083/connectors/customers
```

```sql
SELECT pg_drop_replication_slot('customers');
```

Then register the connector again under a **new name** (its old offsets are kept under the old one). Its first events are a snapshot (`op` `r`) of every row.

When you're done with a connector, delete it and drop its slot:

```bash
curl -s -X DELETE http://localhost:8083/connectors/customers
```

```sql
SELECT pg_drop_replication_slot('customers');
```

See the slots, how much WAL each holds, and whether one was lost:

```sql
SELECT slot_name, active, wal_status, pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn)) FROM pg_replication_slots;
```

Removing the streaming stack doesn't drop slots. Drop them first.

## How it fits

- Kafka 4 in KRaft mode: one node that is broker and controller, no ZooKeeper. Port 9092; 29092 inside the networks.
- Kafka Connect with the Debezium connectors, port 8083. Connector settings and offsets are kept in Kafka topics (`ailab_connect_*`), so it has no volume.
- Kafka UI ([kafbat](https://github.com/kafbat/kafka-ui)), port 8086.
- Network `ailab-streaming`. Kafka and Connect also join `ailab-net`: Connect to reach PostgreSQL, Kafka so other stacks can use it.
- Volume `ailab-kafka-data`: the topics.
- Images: `apache/kafka:4.4.0`, `debezium/connect:3.7.1.Final`, `kafbat/kafka-ui:v1.5.1`.
- Settings are written from `.env` into `kafka.env` and `kafka-ui.env` on each install and update. Edit `.env`, not those files.
- One broker, so every topic has one copy. Fine for learning, not for data you can't lose.

## Back up and remove

The backup has the `ailab-kafka-data` volume, saved while Kafka runs: a message written during the backup may be cut off. Connector settings are in that volume too. The `debezium` role is in the PostgreSQL dump. The slot cap is in the PostgreSQL volume, not the dump: after restoring from the dump, run the installer again. Untested for restore.

A PostgreSQL restore doesn't bring back replication slots. Afterwards, delete the connectors and register them again under new names, so each starts with a fresh snapshot.

Delete everything removes the volume, but not the `debezium` role or the slots. Drop the slots first (above), and the role with `DROP ROLE debezium` once nothing uses it.

## When it breaks

| Problem | Fix |
|---|---|
| Connector fails with "wal_level" | PostgreSQL hasn't restarted since the change. Run `./scripts/install-postgres.sh` |
| Connector fails with "password authentication failed" | Wrong `database.password`. Use `DEBEZIUM_DB_PASSWORD` from `.env` |
| "permission denied for table" | `GRANT SELECT ON <table> TO debezium` |
| A client outside the server times out after connecting | It can't reach the advertised address. Set `KAFKA_ADVERTISED_HOST` in `.env` and run the installer again |
| A container can't reach `ailab-kafka:29092` | It isn't on `ailab-net`. Use `<server>:9092` |
| The disk fills up | A replication slot nobody reads, with the cap off or set high. See above |
| Connector fails with "invalidated" or "requested WAL segment has already been removed" | Its slot hit the cap. Start it over (above) |

## For production

Kafka, Connect and Kafka UI's traffic is plain text, and Kafka and Connect have no login: anyone who reaches ports 9092 and 8083 can read and write topics and create connectors. Keep them on a trusted LAN. One broker means no redundancy. See [Known limits](../guides/production-limits.md).
