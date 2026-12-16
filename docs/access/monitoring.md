# Grafana from your computer

Open `http://<server>:3000` in a browser. Log in as `admin` with `GF_SECURITY_ADMIN_PASSWORD`. Prometheus is on 9090 and Loki on 3100, both without a password.

Can't reach it? Use the tunnel below and open `http://localhost:3000` instead.

## macOS

Read the password or token:

```bash
ssh <user>@<server> "grep ^GF_SECURITY_ADMIN_PASSWORD= ~/.config/containers/systemd/.env"
```

Tunnel, in Terminal. Leave it open:

```bash
ssh -N -L 3000:localhost:3000 <user>@<server>
```

## Windows

Read the password or token, in PowerShell:

```powershell
ssh <user>@<server> "grep ^GF_SECURITY_ADMIN_PASSWORD= ~/.config/containers/systemd/.env"
```

Tunnel, in PowerShell. Leave it open:

```powershell
ssh -N -L 3000:localhost:3000 <user>@<server>
```

## Debian

Read the password or token:

```bash
ssh <user>@<server> "grep ^GF_SECURITY_ADMIN_PASSWORD= ~/.config/containers/systemd/.env"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 3000:localhost:3000 <user>@<server>
```

## Fedora

Read the password or token:

```bash
ssh <user>@<server> "grep ^GF_SECURITY_ADMIN_PASSWORD= ~/.config/containers/systemd/.env"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 3000:localhost:3000 <user>@<server>
```
