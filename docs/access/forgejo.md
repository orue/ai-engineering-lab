# Forgejo from your computer

<!-- cspell:words forgejo -->

Open `http://<server>:3003` in a browser and log in with `FORGEJO_ADMIN_USER` and `FORGEJO_ADMIN_PASSWORD` from `.env` on the server. Clone over HTTP from the same address, or over SSH on port 2222 once your public key is added under **Settings → SSH / GPG keys**.

Can't reach it? Use the tunnel below and open `http://localhost:3003` instead. Clone URLs Forgejo shows still use `FORGEJO_URL`.

## macOS

Read the login, in Terminal:

```bash
ssh <user>@<server> "grep -E '^FORGEJO_(URL|ADMIN_USER|ADMIN_PASSWORD)=' ~/.config/containers/systemd/.env"
```

Clone over SSH:

```bash
git clone ssh://git@<server>:2222/<owner>/<repo>.git
```

Tunnel for the web UI, in Terminal. Leave it open:

```bash
ssh -N -L 3003:localhost:3003 <user>@<server>
```

## Windows

Read the login, in PowerShell:

```powershell
ssh <user>@<server> "grep -E '^FORGEJO_(URL|ADMIN_USER|ADMIN_PASSWORD)=' ~/.config/containers/systemd/.env"
```

Clone over SSH:

```powershell
git clone ssh://git@<server>:2222/<owner>/<repo>.git
```

Tunnel for the web UI, in PowerShell. Leave it open:

```powershell
ssh -N -L 3003:localhost:3003 <user>@<server>
```

## Debian

Read the login, in a terminal:

```bash
ssh <user>@<server> "grep -E '^FORGEJO_(URL|ADMIN_USER|ADMIN_PASSWORD)=' ~/.config/containers/systemd/.env"
```

Clone over SSH:

```bash
git clone ssh://git@<server>:2222/<owner>/<repo>.git
```

Tunnel for the web UI, in a terminal. Leave it open:

```bash
ssh -N -L 3003:localhost:3003 <user>@<server>
```

## Fedora

Read the login, in a terminal:

```bash
ssh <user>@<server> "grep -E '^FORGEJO_(URL|ADMIN_USER|ADMIN_PASSWORD)=' ~/.config/containers/systemd/.env"
```

Clone over SSH:

```bash
git clone ssh://git@<server>:2222/<owner>/<repo>.git
```

Tunnel for the web UI, in a terminal. Leave it open:

```bash
ssh -N -L 3003:localhost:3003 <user>@<server>
```
