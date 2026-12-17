### MongoDB

- **MongoDB**, a document database (optional), on port 27017. No web UI: browse it with MongoDB Compass or `mongosh` from your own computer; the [access guide](docs/access/mongodb.md) shows how to install Compass on macOS, Windows, Debian and Fedora. The installer adds `MONGO_INITDB_ROOT_USERNAME` (`admin`) and a generated `MONGO_INITDB_ROOT_PASSWORD` to `.env`, and warns when the CPU is too old for MongoDB (no AVX, or a Raspberry Pi 4). See [docs/stacks/mongodb.md](docs/stacks/mongodb.md).
