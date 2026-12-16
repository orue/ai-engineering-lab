# Airflow from your computer

Open `http://<server>:8085` in a browser. Log in as `admin` with `AIRFLOW_ADMIN_PASSWORD`.

Airflow redirects to `PIPELINES_URL` in `.env`. Set it to the address you use and run the installer again.

Can't reach it? Use the tunnel below and open `http://localhost:8085` instead.

## macOS

Read the password or token:

```bash
ssh <user>@<server> "grep ^AIRFLOW_ADMIN_PASSWORD= ~/.config/containers/systemd/.env"
```

Tunnel, in Terminal. Leave it open:

```bash
ssh -N -L 8085:localhost:8085 <user>@<server>
```

## Windows

Read the password or token, in PowerShell:

```powershell
ssh <user>@<server> "grep ^AIRFLOW_ADMIN_PASSWORD= ~/.config/containers/systemd/.env"
```

Tunnel, in PowerShell. Leave it open:

```powershell
ssh -N -L 8085:localhost:8085 <user>@<server>
```

## Debian

Read the password or token:

```bash
ssh <user>@<server> "grep ^AIRFLOW_ADMIN_PASSWORD= ~/.config/containers/systemd/.env"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 8085:localhost:8085 <user>@<server>
```

## Fedora

Read the password or token:

```bash
ssh <user>@<server> "grep ^AIRFLOW_ADMIN_PASSWORD= ~/.config/containers/systemd/.env"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 8085:localhost:8085 <user>@<server>
```
