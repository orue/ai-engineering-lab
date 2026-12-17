# Qdrant from your computer

Open `http://<server>:6333/dashboard` in a browser. It asks for an API key: paste `QDRANT_API_KEY` from `.env`.

Your own code uses `http://<server>:6333` with the same key. gRPC (port 6334) isn't opened in the firewall, so from your computer use REST, or tunnel both ports.

Can't reach it? Use the tunnel below and open `http://localhost:6333/dashboard` instead.

## macOS

Read the key:

```bash
ssh <user>@<server> "grep ^QDRANT_API_KEY= ~/.config/containers/systemd/.env"
```

Tunnel, in Terminal. Leave it open:

```bash
ssh -N -L 6333:localhost:6333 -L 6334:localhost:6334 <user>@<server>
```

## Windows

Read the key, in PowerShell:

```powershell
ssh <user>@<server> "grep ^QDRANT_API_KEY= ~/.config/containers/systemd/.env"
```

Tunnel, in PowerShell. Leave it open:

```powershell
ssh -N -L 6333:localhost:6333 -L 6334:localhost:6334 <user>@<server>
```

## Debian

Read the key:

```bash
ssh <user>@<server> "grep ^QDRANT_API_KEY= ~/.config/containers/systemd/.env"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 6333:localhost:6333 -L 6334:localhost:6334 <user>@<server>
```

## Fedora

Read the key:

```bash
ssh <user>@<server> "grep ^QDRANT_API_KEY= ~/.config/containers/systemd/.env"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 6333:localhost:6333 -L 6334:localhost:6334 <user>@<server>
```
