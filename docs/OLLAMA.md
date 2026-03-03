# Ollama — Local LLM Server

Ollama runs large language models locally on your homelab server. It exposes a REST API on port **11434** that you can use from your desktop terminal, scripts, or any application that speaks HTTP.

## API Endpoint

After installation, the Ollama API is available at:

```
http://<server-ip>:11434
```

Replace `<server-ip>` with `localhost` if running on the same machine, or the LAN IP of the server (e.g., `192.168.1.100`).

## Pulling Models

Before you can use a model, you need to pull it:

```bash
# Pull from the server (where Ollama is running)
podman exec ollama ollama pull llama3.2

# Or pull remotely via the API
curl http://<server-ip>:11434/api/pull -d '{"name": "llama3.2"}'
```

### Popular models

| Model | Size | Good for |
|-------|------|----------|
| `llama3.2` | 2 GB | General chat, fast responses |
| `llama3.2:3b` | 2 GB | Balanced speed/quality |
| `llama3.1:8b` | 4.7 GB | Higher quality answers |
| `codellama` | 3.8 GB | Code generation |
| `mistral` | 4.1 GB | General purpose, multilingual |
| `phi3` | 2.2 GB | Small, fast, reasoning |
| `deepseek-coder` | 776 MB | Lightweight code assistant |

See all available models at [ollama.com/library](https://ollama.com/library).

## Using from the Desktop Terminal

### Chat (interactive)

If you have the `ollama` CLI installed on your desktop, point it to the server:

```bash
OLLAMA_HOST=http://<server-ip>:11434 ollama run llama3.2
```

This opens an interactive chat session. Type your prompt and press Enter. Use `/bye` to exit.

### One-shot prompt

```bash
OLLAMA_HOST=http://<server-ip>:11434 ollama run llama3.2 "Explain Docker networking in 3 sentences"
```

### Set as default

Add to your shell profile (`~/.bashrc` or `~/.zshrc`) so you don't have to type the host every time:

```bash
export OLLAMA_HOST=http://<server-ip>:11434
```

Then just use:

```bash
ollama run llama3.2
ollama list
ollama ps
```

### Installing the CLI on your desktop

If you don't have the Ollama CLI on your desktop:

```bash
# macOS
brew install ollama

# Linux
curl -fsSL https://ollama.com/install.sh | sh
```

You do **not** need to run `ollama serve` on your desktop — the server on your homelab is already running it.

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

## Managing the Service

```bash
# Check status
systemctl --user status ollama.service

# Restart
systemctl --user restart ollama.service

# View logs
journalctl --user -u ollama.service -f

# Stop
systemctl --user stop ollama.service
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
