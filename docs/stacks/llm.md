# LLM gateway (Ollama + LiteLLM)

Ollama runs open models on your server. LiteLLM sits in front of it and gives you one OpenAI-style API. Your code calls LiteLLM, so you can change the model later without changing the code. Ollama itself isn't published.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 1 (minimum) / 5-ai |
| You learn | Serving a model, putting one API in front of it, routing between models |
| RAM | about 5 GB (Tier 1 lite about 2.5 GB) |
| Depends on | PostgreSQL |
| Needed by | JupyterLab. Langfuse hooks into it |
| Cloud equivalent | Bedrock / Azure OpenAI |
| Verified | Docker yes. Podman, NVIDIA GPU and arm64 no |

Commands use `docker`. On Podman, use `podman`.

## Install

PostgreSQL has to be running first. Then: **Install a stack → LLM gateway**, or:

```bash
./scripts/install-llm.sh
```

It generates `LITELLM_MASTER_KEY`, creates a `litellm` database in PostgreSQL, starts both containers and pulls one model. The pull takes a few minutes.

The model is `OLLAMA_DEFAULT_MODEL` from `.env` if set. If not, the installer picks one:

| Server | Model |
|---|---|
| CPU | `qwen3:4b-instruct-2507-q4_K_M` |
| Tier 1 lite (8 GB) | `qwen3:1.7b` |
| NVIDIA GPU, 8 GB+ memory, toolkit set up | `qwen3.5:4b-q4_K_M` |

To change it, set `OLLAMA_DEFAULT_MODEL` and run the installer again.

## Check it

```bash
docker exec ailab-ollama ollama list
```

Your model should be listed.

```bash
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:4000/health/liveliness
```

This should print `200`. The real test is a chat request. It reads the key from `.env` without printing it:

```bash
curl http://localhost:4000/v1/chat/completions -H "Authorization: Bearer $(grep ^LITELLM_MASTER_KEY= ~/.config/containers/systemd/.env | cut -d= -f2)" -H 'Content-Type: application/json' -d '{"model":"default","messages":[{"role":"user","content":"Say hi"}]}'
```

You should get JSON with a short reply in `choices`. The first call is slow while the model loads, and CPU-only servers are slow in general.

## Connect

API: `http://<server>:4000/v1`, with `Authorization: Bearer <LITELLM_MASTER_KEY>`. Any OpenAI client works: set the base URL, the key, and the model name `default`.

There is also a model called `embed` (`nomic-embed-text`). It only works after the starter pipeline's `deploy.sh` has pulled it.

## How it fits

- Containers `ailab-ollama` (not published) and `ailab-litellm` (port 4000).
- Networks: private `ailab-llm` for both. LiteLLM also joins `ailab-net`. Ollama doesn't.
- Volume `ailab-ollama-data` holds the models. Images: `ollama/ollama:0.40.21`, `berriai/litellm:v1.112.2`.
- `.env` keys: `OLLAMA_DEFAULT_MODEL`, `LITELLM_MASTER_KEY`, `LITELLM_DB_PASSWORD`, `LITELLM_DATABASE_URL`. `LITELLM_DEFAULT_MODEL` is derived; don't edit it.
- [JupyterLab](jupyter.md) gets the address and key through `LAB_OPENAI_BASE_URL` and `LAB_OPENAI_API_KEY`. Other containers use `http://ailab-litellm:4000/v1`.
- With [Langfuse](langfuse.md) installed, each call is traced. Not verified.

## Add models

Pull it with `docker exec ailab-ollama ollama pull <name>`, then add an entry to `model_list` in `configs/llm/litellm-config.yaml`.

One catch: the installer and **Update containers** copy that file from the repo over the deployed one, so edits made only on the server are lost. There is no override yet. Change the file in the repo instead.

LiteLLM can also route to hosted models (OpenAI and others). That isn't tested here, and it sends your prompts to that provider.

## Back up and remove

The models in `ailab-ollama-data` can be downloaded again. What's worth backing up is the `litellm` database, which the PostgreSQL backup covers. Removing the stack never drops that database.

## When it breaks

| Problem | Fix |
|---|---|
| "PostgreSQL isn't running" | Install it first |
| `Couldn't pull <model>` | Check the network and disk, run the installer again |
| 401 | Wrong key. Use `LITELLM_MASTER_KEY` |
| First request times out | The model is still loading. Retry, or use a smaller model |
| Server freezes or the model is killed | Out of memory. Use a smaller model or Tier 1 lite |
| GPU not used | The container toolkit isn't set up. The installer prints a hint |

## For production

One master key, no TLS (the encryption behind `https`), and anyone who can reach port 4000 can use it. A 4B model on a CPU is slow and simple. See [Known limits](../guides/production-limits.md).
