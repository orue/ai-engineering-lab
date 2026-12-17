# n8n

Builds workflows by connecting boxes in a browser: a trigger (a schedule, a webhook, a new row), then steps that call APIs, databases or an LLM.

**Not verified on a real server.** This page follows the installer and definitions, not a real run.

| | |
|---|---|
| Tier / phase | optional / 2-pipelines |
| You learn | Workflow automation, integrations, webhooks |
| RAM | about 750 MB |
| Depends on | PostgreSQL |
| Works with | LLM gateway (as an OpenAI-compatible model) |
| Cloud equivalent | Step Functions |

It runs one container, `ailab-n8n`.

## Install

PostgreSQL first. Then **Install a stack → n8n**, or:

```bash
./scripts/install-n8n.sh
```

It adds `N8N_DB_PASSWORD`, `N8N_ENCRYPTION_KEY`, `N8N_URL` and `N8N_TIMEZONE` to `.env` and creates an `n8n` database and role in PostgreSQL.

## Check it

```bash
./scripts/health.sh
```

`ailab-n8n` should be running and healthy. Then open n8n. On the first visit it asks you to make the owner account: there's no default login.

## Connect

Address: `N8N_URL` in `.env`, default `http://localhost:5678`. **From another computer, change `N8N_URL` to the server's address and run the installer again.** n8n uses it for its links and for webhook URLs.

To use the lab's models, add an **OpenAI** credential in n8n:

- Base URL: `http://ailab-litellm:4000/v1` when the LLM gateway is on this server, otherwise `http://<llm server>:4000/v1`. The installer prints the right one.
- API key: `LITELLM_MASTER_KEY` from `.env`.

Then use it in an **OpenAI Chat Model** or **AI Agent** node and pick a model the gateway serves.

The lab's PostgreSQL works as a **Postgres** credential too: host `ailab-postgres`, port 5432. Use your own database and role, not `n8n`.

## How it fits

- Port 5678. Joins `ailab-net`.
- Volume `ailab-n8n-data` (`/home/node/.n8n`): n8n's settings file and files nodes write.
- Workflows, credentials and execution history are in the `n8n` database in PostgreSQL.
- Image: n8n 3.6.5.
- Settings are written from `.env` into `n8n.env` on each install and update. Edit `.env`, not that file.
- Schedules use `N8N_TIMEZONE`, the server's timezone when it was installed.

## The encryption key

n8n encrypts the credentials it stores (API keys, passwords) with `N8N_ENCRYPTION_KEY`. **If that key is lost or changed, the saved credentials can't be read**, and you have to enter them all again.

The key is in `.env`, which the backup saves only in `state.tar.gz`. Keep `BACKUP_STATE` on (the default), and keep the key with the PostgreSQL dump when you move n8n.

## Back up and remove

The backup has the `ailab-n8n-data` volume and the `n8n` database (in the PostgreSQL dump), and `.env` in `state.tar.gz`. You need all three to restore n8n. Untested for restore.

Delete everything removes the volume, but not the `n8n` database in PostgreSQL. No script drops databases, so drop it by hand if you want it gone.

## When it breaks

| Problem | Fix |
|---|---|
| "n8n isn't healthy yet" | Probably still setting up the database. Wait, then check `docker logs ailab-n8n` or `journalctl --user -u ailab-n8n.service` |
| "Mismatching encryption keys" in the log | `N8N_ENCRYPTION_KEY` in `.env` isn't the one the volume was made with. Put the old key back |
| Credentials fail with a decrypt error | Same: the key changed. Restore the old key, or enter the credentials again |
| Webhook URLs show `localhost` | Set `N8N_URL` and run the installer again |
| "PostgreSQL isn't running" | Install or start PostgreSQL first |

## For production

Plain HTTP with secure cookies off, so passwords and session cookies cross the network unencrypted; keep it on a trusted LAN or behind a tunnel. Workflows can call anything the server can reach. See [Known limits](../guides/production-limits.md).
