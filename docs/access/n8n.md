# n8n from your computer

Open `http://<server>:5678` in a browser. The first visit asks you to make the owner account; after that, log in with it.

Links and webhook URLs use `N8N_URL` in `.env`. Set it to the address you use and run the installer again.

Can't reach it? Use the tunnel below and open `http://localhost:5678` instead.

## macOS

Read the URL n8n uses:

```bash
ssh <user>@<server> "grep ^N8N_URL= ~/.config/containers/systemd/.env"
```

Tunnel, in Terminal. Leave it open:

```bash
ssh -N -L 5678:localhost:5678 <user>@<server>
```

## Windows

Read the URL n8n uses, in PowerShell:

```powershell
ssh <user>@<server> "grep ^N8N_URL= ~/.config/containers/systemd/.env"
```

Tunnel, in PowerShell. Leave it open:

```powershell
ssh -N -L 5678:localhost:5678 <user>@<server>
```

## Debian

Read the URL n8n uses:

```bash
ssh <user>@<server> "grep ^N8N_URL= ~/.config/containers/systemd/.env"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 5678:localhost:5678 <user>@<server>
```

## Fedora

Read the URL n8n uses:

```bash
ssh <user>@<server> "grep ^N8N_URL= ~/.config/containers/systemd/.env"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 5678:localhost:5678 <user>@<server>
```
