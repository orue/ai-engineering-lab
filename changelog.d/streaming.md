### Added

- **Streaming** (Kafka + Debezium) can be installed: **Install a stack → Streaming**, or `./scripts/install-streaming.sh`. Kafka 4 runs on port 9092, Kafka Connect with the Debezium connectors on 8083, and Kafka UI on 8086 (user `admin`, `KAFKA_UI_PASSWORD` in `.env`). It adds a `debezium` role to PostgreSQL for change data capture. A connector you stop or delete keeps its replication slot. PostgreSQL keeps WAL for it, up to 10 GB (`POSTGRES_MAX_SLOT_WAL_KEEP_SIZE` in `.env`). Past that, PostgreSQL invalidates the slot and the connector has to start over. Drop slots you no longer use (docs/stacks/streaming.md).

### Changed

- **PostgreSQL now runs with `wal_level=logical`**, which Debezium needs. It takes a restart of PostgreSQL: **Update All** does it, or run `./scripts/install-postgres.sh` again. Apps using PostgreSQL lose their connections for a few seconds.
