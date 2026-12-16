# Langfuse from your computer

Open `http://<server>:3001` in a browser. Log in as `admin@ailab.local` with `LANGFUSE_ADMIN_PASSWORD`.

Logins redirect to `LANGFUSE_URL` in `.env`. Set it to the address you use and run the installer again.

Can't reach it? Use the tunnel below and open `http://localhost:3001` instead.

## macOS

Read the password or token:

```bash
ssh <user>@<server> "grep ^LANGFUSE_ADMIN_PASSWORD= ~/.config/containers/systemd/.env"
```

Tunnel, in Terminal. Leave it open:

```bash
ssh -N -L 3001:localhost:3001 <user>@<server>
```

## Windows

Read the password or token, in PowerShell:

```powershell
ssh <user>@<server> "grep ^LANGFUSE_ADMIN_PASSWORD= ~/.config/containers/systemd/.env"
```

Tunnel, in PowerShell. Leave it open:

```powershell
ssh -N -L 3001:localhost:3001 <user>@<server>
```

## Debian

Read the password or token:

```bash
ssh <user>@<server> "grep ^LANGFUSE_ADMIN_PASSWORD= ~/.config/containers/systemd/.env"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 3001:localhost:3001 <user>@<server>
```

## Fedora

Read the password or token:

```bash
ssh <user>@<server> "grep ^LANGFUSE_ADMIN_PASSWORD= ~/.config/containers/systemd/.env"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 3001:localhost:3001 <user>@<server>
```
