# Open WebUI

<!-- cspell:words webui -->

A chat page in the browser, like ChatGPT, for the models the lab's [LLM gateway](llm.md) serves. It also does chat history, file uploads to ask questions about, and shared prompts.

**Not verified on a real server.** This page follows the installer and definitions, not a real run.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | optional / 5-ai |
| You learn | Prompting, comparing models, chat over your own files |
| RAM | about 1 GB (hard limit 2 GB) |
| Depends on | LLM gateway |
| Cloud equivalent | none |

## Install

The LLM gateway first. Then **Install a stack → Open WebUI**, or:

```bash
./scripts/install-open-webui.sh
```

It generates `WEBUI_SECRET_KEY` in `.env` and points Open WebUI at LiteLLM with `LITELLM_MASTER_KEY`. The first start pulls an image of about 4 GB.

## Check it

Open `http://<server>:8080` and create an account. **The first account made becomes the admin**, so do this right after installing. Later sign-ups wait as *pending* until the admin approves them under **Admin Panel → Users**.

Pick `default` in the model list and send a message. An answer means the gateway and the model work.

## How it fits

- Container `ailab-open-webui`, port 8080, networks `ailab-open-webui` and `ailab-net`.
- Volume `ailab-open-webui-data` holds users, chats, uploads and settings.
- Image `ghcr.io/open-webui/open-webui:v0.14.0`.
- Models come from [LiteLLM](llm.md) only. Open WebUI's own Ollama connection is off (`ENABLE_OLLAMA_API=false`).
- The gateway's address and key are written from `.env` into `open-webui.env` on each install and update.

**Open WebUI keeps the connection in its own database after the first start.** If the gateway's key or address changes later (say LiteLLM moves to another server), running the installer again isn't enough: change it under **Admin Panel → Settings → Connections**.

## Back up and remove

Everything is in the `ailab-open-webui-data` volume, so **Back up now** covers it (restore untested). Keep data keeps it. Delete everything removes it, with all accounts and chats.

`WEBUI_SECRET_KEY` signs the logins. It's in `.env`, so keep `BACKUP_STATE` on. A new key only signs everyone out.

## When it breaks

| Problem | Fix |
|---|---|
| "The LLM gateway isn't running" | Install the LLM gateway first, or start it |
| No models in the list | Check `./scripts/health.sh` for LiteLLM, then **Admin Panel → Settings → Connections** |
| "Open WebUI isn't healthy yet" | The image pull or first start is slow. Wait, then check its logs |
| Page won't open from your computer | [Accessing the lab](../guides/accessing-the-lab.md) |

## For production

Plain HTTP, and open sign-up (new accounts wait for approval). Every user's chats go through the one LiteLLM master key, so there's no per-user limit or cost tracking. See [Known limits](../guides/production-limits.md).
