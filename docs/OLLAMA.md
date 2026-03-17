# Ollama — Local LLM Server

Ollama runs large language models locally on your homelab server. It exposes a REST API on port **11434** that you can use from your desktop terminal, scripts, or any application that speaks HTTP.

## API Endpoint

After installation, the Ollama API is available at:

```
http://<server-ip>:11434
```

Replace `<server-ip>` with `localhost` if running on the same machine, or the LAN IP of the server (e.g., `192.168.1.100`).

## Loading Models onto the Server

Before you can use a model, pull it onto the server. You can do this from the desktop — no SSH needed.

### Pull from your desktop CLI

```bash
# With OLLAMA_HOST set in your shell:
ollama pull llama3.2

# Or one-off:
OLLAMA_HOST=http://10.0.0.21:11434 ollama pull mistral
```

### Pull via the REST API

```bash
curl http://10.0.0.21:11434/api/pull -d '{"name": "mistral"}'
```

### Pull from the server directly (SSH)

```bash
podman exec ollama ollama pull llama3.2
# "ollama" is the container name (ContainerName=ollama in the quadlet)
```

### List what's already downloaded

```bash
ollama list
# or
curl http://10.0.0.21:11434/api/tags
```

### Remove a model to free disk space

```bash
ollama rm codellama
# or
curl -X DELETE http://10.0.0.21:11434/api/delete -d '{"name": "codellama"}'
```

### Browse all available models

Visit **[ollama.com/library](https://ollama.com/library)** to search and filter. Each model page shows available tags (sizes), parameters, and use cases.

You can also search from the CLI:

```bash
ollama search code        # find code-focused models
ollama search embed       # find embedding models
```

### Recommended models by use case

| Model | Size | Best for |
|-------|------|----------|
| `llama3.2` | 2 GB | General chat, fast |
| `llama3.1:8b` | 4.7 GB | Higher quality answers |
| `llama3.1:70b` | 40 GB | Best quality (needs lots of RAM/VRAM) |
| `mistral` | 4.1 GB | General purpose, multilingual |
| `mistral-nemo` | 7.1 GB | Long context (128k), strong reasoning |
| `codellama` | 3.8 GB | Code generation (multi-language) |
| `deepseek-coder-v2` | 8.9 GB | Code, strong at reasoning |
| `qwen2.5-coder` | 4.7 GB | Code, very capable for its size |
| `phi3` | 2.2 GB | Small, fast, good reasoning |
| `phi4` | 9.1 GB | Microsoft's best small model |
| `gemma2` | 5.4 GB | Google's open model, fast |
| `nomic-embed-text` | 274 MB | Text embeddings (for RAG/search) |
| `mxbai-embed-large` | 669 MB | Higher quality embeddings |

> **Tip:** Model tags like `:3b`, `:7b`, `:13b` refer to parameter count — larger = smarter but slower and more RAM. Start with the default tag (usually 7–8B) and size up or down based on your hardware.

## Using from Your Desktop

Ollama is already running on your server as a Podman container. **Do not run `ollama serve` on the desktop** — connect to the server instead. All options below use `http://10.0.0.21:11434` as the server address.

### Option 1 — Ollama CLI (terminal)

Install the CLI on your desktop (no server needed locally):

```bash
# macOS
brew install ollama

# Linux
curl -fsSL https://ollama.com/install.sh | sh
```

Set the server as default in your shell profile (`~/.zshrc` or `~/.bashrc`):

```bash
export OLLAMA_HOST=http://10.0.0.21:11434
```

Then use it normally:

```bash
ollama run llama3.2                           # interactive chat
ollama run llama3.2 "Explain Podman briefly"  # one-shot prompt
ollama list                                   # models on the server
ollama ps                                     # currently loaded models
ollama pull mistral                           # pull a new model onto the server
```

Without the env var set permanently, prefix each command:

```bash
OLLAMA_HOST=http://10.0.0.21:11434 ollama run llama3.2
```

### Option 2 — Open WebUI (browser)

If Open WebUI is running in your homelab, open it in any browser and configure it to use Ollama at `http://10.0.0.21:11434`. This gives you a ChatGPT-like interface with model switching, conversation history, and file uploads — no CLI needed.

### Option 3 — VS Code / IDE extensions

| Extension | Setup |
|-----------|-------|
| **Continue** | Settings → `ollama` provider → set base URL to `http://10.0.0.21:11434` |
| **Cline** | Settings → Ollama → API base `http://10.0.0.21:11434` |
| **Twinny** | Extension settings → set Ollama host to `10.0.0.21` and port `11434` |
| **Cursor** | Models → Ollama → base URL `http://10.0.0.21:11434` |

These give you inline code completion and chat directly in the editor, backed by your server's models.

### Option 4 — curl / REST API

Suitable for scripting or testing. See the [REST API section](#using-the-rest-api) below.

### Option 5 — Python / JavaScript

Use the official libraries pointed at your server. See [Python](#using-from-python) and [JavaScript](#using-from-javascript--nodejs) sections below.

## Using the REST API

### Generate a completion

```bash
curl http://<server-ip>:11434/api/generate \
  -d '{
    "model": "llama3.2",
    "prompt": "What is the capital of France?",
    "stream": false
  }'
```

The response JSON contains the `response` field with the model's answer.

### Streaming responses

Remove `"stream": false` (or set it to `true`) to receive the response token-by-token:

```bash
curl http://<server-ip>:11434/api/generate \
  -d '{
    "model": "llama3.2",
    "prompt": "Write a haiku about containers"
  }'
```

Each line is a JSON object with a `response` field containing the next token.

### Chat API (multi-turn)

```bash
curl http://<server-ip>:11434/api/chat \
  -d '{
    "model": "llama3.2",
    "messages": [
      {"role": "system", "content": "You are a helpful assistant."},
      {"role": "user", "content": "What is Podman?"}
    ],
    "stream": false
  }'
```

### List available models

```bash
curl http://<server-ip>:11434/api/tags
```

### Check if Ollama is running

```bash
curl http://<server-ip>:11434/
# Returns: "Ollama is running"
```

### Show model details

```bash
curl http://<server-ip>:11434/api/show \
  -d '{"name": "llama3.2"}'
```

### Delete a model

```bash
curl -X DELETE http://<server-ip>:11434/api/delete \
  -d '{"name": "llama3.2"}'
```

## Using from Python

```python
import requests

response = requests.post("http://<server-ip>:11434/api/generate", json={
    "model": "llama3.2",
    "prompt": "Explain Kubernetes in simple terms",
    "stream": False
})

print(response.json()["response"])
```

### With the official Python library

```bash
pip install ollama
```

```python
import ollama

client = ollama.Client(host="http://<server-ip>:11434")
response = client.chat(model="llama3.2", messages=[
    {"role": "user", "content": "What is a container?"}
])

print(response["message"]["content"])
```

## Using from JupyterHub (same server)

The JupyterHub and Ollama containers run on **separate Podman networks** (`jupyterhub.network` and `ollama.network`), so JupyterHub cannot reach Ollama by container name. Instead, use the special hostname `host.containers.internal`, which Podman resolves to the host machine from inside any container.

```
http://host.containers.internal:11434
```

### In a notebook cell

```python
import requests

OLLAMA_BASE = "http://host.containers.internal:11434"

response = requests.post(f"{OLLAMA_BASE}/api/generate", json={
    "model": "llama3.2",
    "prompt": "Explain gradient descent in simple terms",
    "stream": False
})
print(response.json()["response"])
```

### With the official ollama library

```python
# In a terminal inside JupyterHub:
# pip install ollama

import ollama

client = ollama.Client(host="http://host.containers.internal:11434")
response = client.chat(model="llama3.2", messages=[
    {"role": "user", "content": "What is a Jupyter notebook?"}
])
print(response["message"]["content"])
```

### Set as environment variable in the notebook

```python
import os
os.environ["OLLAMA_HOST"] = "http://host.containers.internal:11434"
```

### Verify connectivity from inside JupyterHub

Open a terminal in JupyterHub (File → New → Terminal) and run:

```bash
curl http://host.containers.internal:11434/
# Expected: Ollama is running

curl http://host.containers.internal:11434/api/tags
# Lists available models
```

> **Alternatives:** The server's LAN IP (`http://10.0.0.21:11434`) works identically from inside the container.
>
> The Ollama container name is **`ollama`**, but it is **not reachable by name** from JupyterHub because they run on separate Podman networks (`ollama.network` vs `jupyterhub.network`). If you ever connect both containers to a shared network, you could then use `http://ollama:11434` instead.

## Using from JavaScript / Node.js

```javascript
const response = await fetch("http://<server-ip>:11434/api/generate", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
        model: "llama3.2",
        prompt: "What is a homelab?",
        stream: false
    })
});

const data = await response.json();
console.log(data.response);
```

## GPU Acceleration

If Ollama was installed with GPU support (NVIDIA), models will automatically use the GPU. Verify with:

```bash
curl http://<server-ip>:11434/api/ps
```

The response shows which models are loaded and whether they are using GPU (`gpu`) or CPU (`cpu`) processing.

## Common Mistakes

**Do not run `ollama serve` on the server.** It is already running inside the Podman container. Running it again causes:
```
Error: listen tcp 10.0.0.21:11434: bind: can't assign requested address
```
Use `podman exec ollama ollama <command>` for server-side operations, or connect remotely from your desktop.

## Managing the Service

The container name is **`ollama`** (set via `ContainerName=ollama` in the quadlet). The systemd service is **`ollama.service`**.

```bash
# Check status
systemctl --user status ollama.service

# Restart
systemctl --user restart ollama.service

# View logs
journalctl --user -u ollama.service -f

# Stop
systemctl --user stop ollama.service

# Run ollama CLI commands inside the container
podman exec ollama ollama list
podman exec ollama ollama ps
podman exec -it ollama ollama run llama3.2
```

## Useful API Endpoints

| Method | Endpoint | Description |
|--------|----------|-------------|
| GET | `/` | Health check |
| POST | `/api/generate` | Generate completion |
| POST | `/api/chat` | Multi-turn chat |
| POST | `/api/pull` | Pull a model |
| POST | `/api/show` | Model details |
| GET | `/api/tags` | List models |
| GET | `/api/ps` | Running models |
| DELETE | `/api/delete` | Delete a model |
| POST | `/api/embeddings` | Generate embeddings |
