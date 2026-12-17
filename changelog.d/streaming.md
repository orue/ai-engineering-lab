### Added

- **Streaming** (Kafka + Debezium) can be installed: **Install a stack → Streaming**, or `./scripts/install-streaming.sh`. Kafka 4 runs on port 9092, Kafka Connect with the Debezium connectors on 8083, and Kafka UI on 8086 (user `admin`, `KAFKA_UI_PASSWORD` in `.env`). It adds a `debezium` role to PostgreSQL for change data capture. A connector you stop or delete keeps its replication slot, and PostgreSQL keeps WAL for it until the disk fills: drop the slot (docs/stacks/streaming.md).

### Changed

- **PostgreSQL now runs with `wal_level=logical`**, which Debezium needs. It takes a restart of PostgreSQL: **Update All** does it, or run `./scripts/install-postgres.sh` again. Apps using PostgreSQL lose their connections for a few seconds.
