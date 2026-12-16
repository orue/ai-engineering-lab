# JupyterLab from your computer

Open `http://<server>:8888` in a browser. It asks for `JUPYTER_TOKEN`. Nothing to install: notebooks run on the server.

Can't reach it? Use the tunnel below and open `http://localhost:8888` instead.

## macOS

Read the password or token:

```bash
ssh <user>@<server> "grep ^JUPYTER_TOKEN= ~/.config/containers/systemd/.env"
```

Tunnel, in Terminal. Leave it open:

```bash
ssh -N -L 8888:localhost:8888 <user>@<server>
```

## Windows

Read the password or token, in PowerShell:

```powershell
ssh <user>@<server> "grep ^JUPYTER_TOKEN= ~/.config/containers/systemd/.env"
```

Tunnel, in PowerShell. Leave it open:

```powershell
ssh -N -L 8888:localhost:8888 <user>@<server>
```

## Debian

Read the password or token:

```bash
ssh <user>@<server> "grep ^JUPYTER_TOKEN= ~/.config/containers/systemd/.env"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 8888:localhost:8888 <user>@<server>
```

## Fedora

Read the password or token:

```bash
ssh <user>@<server> "grep ^JUPYTER_TOKEN= ~/.config/containers/systemd/.env"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 8888:localhost:8888 <user>@<server>
```
