# LLM gateway (Ollama + LiteLLM)

**For:** learners (call a language model from code, with no API key or account), engineers (one OpenAI-compatible endpoint for every app), production readers (see [Production notes](#production-notes)).

| | |
|---|---|
| Tier | 1: minimum |
| Learning phase | 5-ai |
| RAM (estimate) | about 5 GB (limits: Ollama 6 GB, LiteLLM 1.5 GB). Tier 1 lite budgets 2.5 GB with a smaller model |
| Depends on | PostgreSQL |
| Needed by | JupyterLab, Langfuse (optional hook) |
| Skills | LLM serving, API gateway, model routing |
| Cloud equivalent | Bedrock / Azure OpenAI |
| Verified on a real server | Docker: yes. Podman: no. NVIDIA GPU: no. arm64: no |

## What it is

- **Ollama** downloads and runs open models on your server (on the CPU, or on an NVIDIA GPU when the container toolkit is set up).
- **LiteLLM** is a **gateway**: one web API that speaks the OpenAI format. Your code calls LiteLLM, and LiteLLM calls Ollama. Later you can point it at a different model or provider without changing your code.

Ollama is deliberately **not published**. Only LiteLLM is reachable.

## Install

PostgreSQL must be installed and running first. The installer stops if it is not.

Menu: **Install a stack → LLM gateway**. Or:

```bash
./scripts/install-llm.sh
```

The installer:
- generates `LITELLM_MASTER_KEY` and `LITELLM_DB_PASSWORD` in `.env`;
- creates a `litellm` role and database in PostgreSQL;
- starts both containers;
- pulls **one** model, once. This takes a few minutes.

**Which model?** `OLLAMA_DEFAULT_MODEL` in `.env`, if set. Otherwise the installer picks:

| Server | Model |
|---|---|
| Normal (CPU) | `qwen3:4b-instruct-2507-q4_K_M` |
| Tier 1 lite (8 GB) | `qwen3:1.7b` |
| NVIDIA GPU with 8 GB or more of memory and the toolkit | `qwen3.5:4b-q4_K_M` |

To use another model, set `OLLAMA_DEFAULT_MODEL` in `.env` and run the installer again.

## Check it works

Commands use `docker`; on Podman use `podman`.

```bash
docker exec ailab-ollama ollama list
```

Expect your default model in the list.

```bash
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:4000/health/liveliness
```

Expect `200`, run on the server.

The real test is a chat request. The installer prints one at the end. It reads the key from `.env` without printing it:

```bash
curl http://localhost:4000/v1/chat/completions -H "Authorization: Bearer $(grep ^LITELLM_MASTER_KEY= ~/.config/containers/systemd/.env | cut -d= -f2)" -H 'Content-Type: application/json' -d '{"model":"default","messages":[{"role":"user","content":"Say hi"}]}'
```

Expect JSON with a `choices` list holding a short reply. The first call may be slow while the model loads into memory. A CPU-only server is slow in general. Ollama keeps the model loaded for 10 minutes after use (`OLLAMA_KEEP_ALIVE=10m`).

## Reach it

| What | Address | Credentials |
|---|---|---|
| LiteLLM API | `http://<server>:4000/v1` | `Authorization: Bearer <LITELLM_MASTER_KEY>` |

Model names in requests: `default` (your chat model) and `embed` (`nomic-embed-text`, for embeddings; the starter pipeline's `deploy.sh` pulls that model, so `embed` does not answer before then).

From your own code, any OpenAI client works. Set the base URL to `http://<server>:4000/v1`, the key to your master key, and the model to `default`.

## How it connects

| | |
|---|---|
| Containers | `ailab-ollama` (not published), `ailab-litellm` |
| Port | 4000 (LiteLLM). Ollama's 11434 stays inside |
| Networks | `ailab-llm` (private: Ollama and LiteLLM). LiteLLM also joins `ailab-net`. Ollama does not |
| Volume | `ailab-ollama-data` (downloaded models) |
| `.env` keys | `OLLAMA_DEFAULT_MODEL`, `LITELLM_DEFAULT_MODEL` (derived, do not edit), `LITELLM_MASTER_KEY`, `LITELLM_DB_PASSWORD`, `LITELLM_DATABASE_URL` |
| Images | `ollama/ollama:0.40.21`, `berriai/litellm:v1.112.2` |
| Database | `litellm` in [PostgreSQL](postgres.md) |

Who calls it:
- [JupyterLab](jupyter.md) reads `LAB_OPENAI_BASE_URL` and `LAB_OPENAI_API_KEY` from `.env` (its installer writes them) and exposes them as `OPENAI_BASE_URL` and `OPENAI_API_KEY`.
- Other containers use `http://ailab-litellm:4000/v1` on `ailab-net`.
- Langfuse, if installed, turns on a LiteLLM callback that records each call as a trace. *Unverified.*

## Swap or extend

- **Another model of the same kind:** set `OLLAMA_DEFAULT_MODEL` and re-run the installer. The `default` name then points to it.
- **A model in addition:** pull it with `docker exec ailab-ollama ollama pull <name>`, and add an entry to the `model_list` in `configs/llm/litellm-config.yaml`.
- **A caveat:** the installer and **Update containers** copy that file from the repo to the deployed `litellm-config.yaml` every time, so a change made only on the server is lost. I found no supported override. Changing the repo file works, but a later `git pull` can then conflict. Treat this as a rough edge.
- **A hosted model (OpenAI, Anthropic and so on):** LiteLLM can route to them with another entry in the same file. Not tested here, and it sends your prompts to that provider.

## Backup and removal

- **Back up:** the `ailab-ollama-data` volume holds the models, which you can download again. The data worth keeping is LiteLLM's database in PostgreSQL, which the PostgreSQL backup covers. *Backup is unverified.*
- **Remove, keep data:** keeps downloaded models and the database.
- **Remove, delete everything:** deletes the models. The next install downloads them again. The `litellm` database in PostgreSQL stays (no script drops databases).

## Common failures

| Symptom | Cause | Fix |
|---|---|---|
| Installer says PostgreSQL isn't running | The gateway needs it | Install PostgreSQL first |
| `Couldn't pull <model>` | No network, or a full disk | Fix that, then run `./scripts/install-llm.sh` again |
| Request returns 401 | Wrong key | Use `LITELLM_MASTER_KEY` |
| Request times out the first time | Model loading on a slow CPU | Wait and retry, or use a smaller model |
| The model is killed or the server freezes | Not enough memory | Use Tier 1 lite or a smaller model |
| GPU present but unused | Container toolkit is not set up | The installer prints a hint. Run it again after setting up the toolkit |

## Production notes

- One master key for everything. LiteLLM supports per-user keys and budgets, but the lab does not set them up.
- No TLS, and the API is open to whoever can reach port 4000.
- A 4B model on a CPU gives slow, simple answers. It is a learning tool.
- Models are pulled by name and tag, not pinned by digest.
- See [Known limits for production](../guides/production-limits.md).
