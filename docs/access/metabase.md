# Metabase from your computer

Open `http://<server>:3002` in a browser. On the first visit, make the admin account there. After that, log in with it.

Can't reach it? Use the tunnel below and open `http://localhost:3002` instead.

## macOS

Tunnel, in Terminal. Leave it open:

```bash
ssh -N -L 3002:localhost:3002 <user>@<server>
```

## Windows

Tunnel, in PowerShell. Leave it open:

```powershell
ssh -N -L 3002:localhost:3002 <user>@<server>
```

## Debian

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 3002:localhost:3002 <user>@<server>
```

## Fedora

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 3002:localhost:3002 <user>@<server>
```
