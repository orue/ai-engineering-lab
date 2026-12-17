# MLflow from your computer

Open `http://<server>:5000` in a browser. There's no login.

To log runs from your own Python, install the client (`pip install mlflow-skinny==3.18.1`) and use `mlflow.set_tracking_uri("http://<server>:5000")`. Files go through MLflow, so you need no S3 key.

"Invalid Host header"? You opened it by a name MLflow doesn't know. Add that name to `MLFLOW_ALLOWED_HOSTS` in `.env` on the server and run `./scripts/install-mlflow.sh` again, or use the server's IP address.

Can't reach it? Use the tunnel below and open `http://localhost:5000` instead.

## macOS

Port 5000 is taken on macOS by AirPlay Receiver, so the tunnel uses 5001. In Terminal, leave it open:

```bash
ssh -N -L 5001:localhost:5000 <user>@<server>
```

Then open `http://localhost:5001`.

## Windows

Tunnel, in PowerShell. Leave it open:

```powershell
ssh -N -L 5000:localhost:5000 <user>@<server>
```

## Debian

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 5000:localhost:5000 <user>@<server>
```

## Fedora

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 5000:localhost:5000 <user>@<server>
```
