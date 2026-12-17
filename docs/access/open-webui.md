# Open WebUI from your computer

Open `http://<server>:8080` in a browser. Nothing to install. Create an account: the first one made becomes the admin.

Can't reach it? Use the tunnel below and open `http://localhost:8080` instead.

## macOS

Tunnel, in Terminal. Leave it open:

```bash
ssh -N -L 8080:localhost:8080 <user>@<server>
```

## Windows

Tunnel, in PowerShell. Leave it open:

```powershell
ssh -N -L 8080:localhost:8080 <user>@<server>
```

## Debian

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 8080:localhost:8080 <user>@<server>
```

## Fedora

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 8080:localhost:8080 <user>@<server>
```
