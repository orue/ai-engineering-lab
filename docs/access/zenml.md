# ZenML from your computer

<!-- cspell:words zenml -->

Open `http://<server>:8237` in a browser. Log in as `admin` with `ZENML_ADMIN_PASSWORD` from `.env` on the server.

To run pipelines from your own Python, install the client, the same version as the server (`pip install "zenml==0.99.0"`), then:

```bash
zenml login http://<server>:8237
```

Open the link it prints and click **Authorize**.

Can't reach it? Use the tunnel below, open `http://localhost:8237`, and log in with `zenml login http://localhost:8237`.

## macOS

Tunnel, in Terminal. Leave it open:

```bash
ssh -N -L 8237:localhost:8237 <user>@<server>
```

## Windows

Tunnel, in PowerShell. Leave it open:

```powershell
ssh -N -L 8237:localhost:8237 <user>@<server>
```

## Debian

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 8237:localhost:8237 <user>@<server>
```

## Fedora

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 8237:localhost:8237 <user>@<server>
```
