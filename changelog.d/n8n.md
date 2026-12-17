### Added

- **n8n** (workflow automation) can be installed: **Install a stack → n8n**, or `./scripts/install-n8n.sh`. It runs on port 5678 and keeps its workflows and credentials in a new `n8n` database in PostgreSQL. You make the owner account on your first visit. Its encryption key is `N8N_ENCRYPTION_KEY` in `.env`: lose it and the saved credentials can't be read, so keep `BACKUP_STATE` on.
