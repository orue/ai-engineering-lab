# vLLM

<!-- cspell:words vllm Qwen AWQ Turing huggingface -->

Serves one model on your NVIDIA GPU, faster than Ollama when several requests come at once. You call it through the same LiteLLM gateway as Ollama, as the model `vllm`.

**Not verified on a real server.** This page follows the installer and definitions, not a real run.

| | |
|---|---|
| Tier / phase | optional / 5-ai |
| You learn | GPU model serving, batching, quantized models |
| RAM | up to 12 GB (hard limit), plus the GPU's own memory |
| Needs | an NVIDIA GPU with 8 GB or more, the NVIDIA Container Toolkit, the LLM gateway on this server |
| Cloud equivalent | SageMaker endpoints |

## Install

Install the LLM gateway first. Then menu: **Install a stack → vLLM**, or:

```bash
./scripts/install-vllm.sh
```

It suggests a model for your GPU's memory and saves your choice as `VLLM_MODEL` in `.env`. The first start downloads the model (several GB), so it can take a while. Follow it:

```bash
journalctl --user -fu ailab-vllm.service   # Podman
docker logs -f ailab-vllm                  # Docker
```

If the GPU isn't usable from containers, the installer stops and prints the command that sets up the NVIDIA Container Toolkit.

## Which model fits

The installer suggests these (4-bit AWQ models, which need a Turing card or newer: RTX 20xx and up):

| GPU memory | Suggested model |
|---|---|
| 8 to 11 GB | `Qwen/Qwen2.5-3B-Instruct-AWQ` |
| 12 to 15 GB | `Qwen/Qwen2.5-7B-Instruct-AWQ` |
| 16 to 30 GB | `Qwen/Qwen2.5-14B-Instruct-AWQ` |
| 32 GB and up | `Qwen/Qwen2.5-32B-Instruct-AWQ` |

Rough rule: the weights take about half a GB per billion parameters at 4 bits, 2 GB per billion at 16 bits. What's left of 90% of the GPU's memory holds the context. Any model on Hugging Face that vLLM supports works.

## Change the model

Edit `~/.config/containers/systemd/.env`:

```bash
VLLM_MODEL=Qwen/Qwen2.5-7B-Instruct-AWQ
```

Then run `./scripts/install-vllm.sh` again. LiteLLM still calls it `vllm`, so apps need no change. The old weights stay in the cache volume; remove the stack with **Delete everything** and reinstall to free that space.

Other settings in `.env`:

| Setting | Default | What it does |
|---|---|---|
| `VLLM_MAX_MODEL_LEN` | 8192 | Longest context, in tokens. Lower it if the model doesn't fit |
| `VLLM_GPU_MEMORY_UTILIZATION` | 0.90 | Share of GPU memory vLLM takes |
| `VLLM_EXTRA_ARGS` | empty | More `vllm serve` flags, e.g. `--enforce-eager` |
| `HF_TOKEN` | empty | Hugging Face token, for gated models such as Llama or Gemma |

Ollama keeps running on the same GPU. With a small card, both may not fit: lower `VLLM_GPU_MEMORY_UTILIZATION`, or stop Ollama's model (it unloads after 10 minutes idle).

## Call it

Through LiteLLM, with the model `vllm`, from the server:

```bash
curl http://localhost:4000/v1/chat/completions \
  -H "Authorization: Bearer $(grep ^LITELLM_MASTER_KEY= ~/.config/containers/systemd/.env | cut -d= -f2)" \
  -H 'Content-Type: application/json' \
  -d '{"model":"vllm","messages":[{"role":"user","content":"Say hi"}]}'
```

From JupyterLab or any OpenAI client:

```python
import os
from openai import OpenAI

client = OpenAI(base_url="http://ailab-litellm:4000/v1", api_key=os.environ["LITELLM_MASTER_KEY"])
reply = client.chat.completions.create(model="vllm", messages=[{"role": "user", "content": "Say hi"}])
print(reply.choices[0].message.content)
```

## How it fits

- Container `ailab-vllm`, networks `ailab-vllm` and `ailab-net`. No published port: only LiteLLM calls it, at `http://ailab-vllm:8000/v1`, so both must run on the same server.
- Volume `ailab-vllm-cache` holds the downloaded weights.
- Image `vllm/vllm-openai:v0.35.0`. Usage stats are off.
- `vllm.env` is written from `.env` on each install and update. Edit `.env`, not that file.
- The `vllm` entry is added to LiteLLM's deployed `litellm-config.yaml` while vLLM is installed.

## Back up and remove

The cache volume only holds weights you can download again, and it is large. Leave `vllm` out of `BACKUP_STACKS` ([backups](../BACKUP.md)).

After removing vLLM, LiteLLM still lists `vllm` until the LLM stack's config is copied again: run **Update All** or `./scripts/install-llm.sh`.

## When it breaks

| Problem | Fix |
|---|---|
| `CUDA out of memory` at start | Pick a smaller model or lower `VLLM_MAX_MODEL_LEN`. Check Ollama isn't holding the GPU (`nvidia-smi`) |
| Stuck downloading, or `401` / `403` from Hugging Face | A gated model: set `HF_TOKEN` in `.env` and accept the model's license on huggingface.co |
| LiteLLM says the `vllm` model doesn't exist | Run `./scripts/install-vllm.sh` again; it adds the entry and restarts LiteLLM |
| LiteLLM answers `Connection refused` for `vllm` | vLLM is still loading the model. Wait until `ailab-vllm` is healthy |
| `AWQ ... not supported` | The card is older than Turing. Use a 16-bit model that fits, e.g. `Qwen/Qwen2.5-1.5B-Instruct` |

## For production

vLLM has no key of its own; LiteLLM's key guards it, and it isn't published. See [Known limits](../guides/production-limits.md).
