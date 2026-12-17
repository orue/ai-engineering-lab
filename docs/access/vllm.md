# vLLM from your computer

vLLM has no port of its own. You reach it through the LLM gateway at `http://<server>:4000/v1`, with the LiteLLM key and the model `vllm`. Any OpenAI client works.

## macOS

Read the key:

```bash
ssh <user>@<server> "grep ^LITELLM_MASTER_KEY= ~/.config/containers/systemd/.env"
```

Send a message:

```bash
export LITELLM_KEY=<key>
curl http://<server>:4000/v1/chat/completions -H "Authorization: Bearer $LITELLM_KEY" -H 'Content-Type: application/json' -d '{"model":"vllm","messages":[{"role":"user","content":"Say hi"}]}'
```

Tunnel, if the port isn't reachable:

```bash
ssh -N -L 4000:localhost:4000 <user>@<server>
```

## Windows

Read the key, in PowerShell:

```powershell
ssh <user>@<server> "grep ^LITELLM_MASTER_KEY= ~/.config/containers/systemd/.env"
```

Send a message:

```powershell
$key = "<key>"
$body = @{ model = "vllm"; messages = @(@{ role = "user"; content = "Say hi" }) } | ConvertTo-Json -Depth 4
(Invoke-RestMethod http://<server>:4000/v1/chat/completions -Method Post -Headers @{ Authorization = "Bearer $key" } -ContentType "application/json" -Body $body).choices[0].message.content
```

Tunnel, if the port isn't reachable:

```powershell
ssh -N -L 4000:localhost:4000 <user>@<server>
```

## Debian

Read the key:

```bash
ssh <user>@<server> "grep ^LITELLM_MASTER_KEY= ~/.config/containers/systemd/.env"
```

Install `curl` if you don't have it:

```bash
sudo apt install curl
```

Send a message:

```bash
export LITELLM_KEY=<key>
curl http://<server>:4000/v1/chat/completions -H "Authorization: Bearer $LITELLM_KEY" -H 'Content-Type: application/json' -d '{"model":"vllm","messages":[{"role":"user","content":"Say hi"}]}'
```

Tunnel, if the port isn't reachable:

```bash
ssh -N -L 4000:localhost:4000 <user>@<server>
```

## Fedora

Read the key:

```bash
ssh <user>@<server> "grep ^LITELLM_MASTER_KEY= ~/.config/containers/systemd/.env"
```

Send a message:

```bash
export LITELLM_KEY=<key>
curl http://<server>:4000/v1/chat/completions -H "Authorization: Bearer $LITELLM_KEY" -H 'Content-Type: application/json' -d '{"model":"vllm","messages":[{"role":"user","content":"Say hi"}]}'
```

Tunnel, if the port isn't reachable:

```bash
ssh -N -L 4000:localhost:4000 <user>@<server>
```
