# Lakehouse from your computer

<!-- cspell:words lakekeeper trino pyiceberg -->

Open these in a browser. There's no login.

- Lakekeeper, the catalog: `http://<server>:8181/ui`
- Trino: `http://<server>:8082` (type any user name)
- Spark UI: `http://<server>:8087`

To use the tables from your own Python, point PyIceberg at `http://<server>:8181/catalog` with warehouse `lakehouse`, and give it the S3 key from `.env` on the server (`S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY`). Lakekeeper tells clients the storage address the containers use (`ailab-garage:3900`), which your computer can't reach, so this works best from JupyterLab on the server. Spark Connect isn't reachable from outside the server.

For SQL from your computer, any Trino client works: DBeaver, or the `trino` command-line client, at `<server>:8082`, catalog `iceberg`.

Can't reach them? Use the tunnel below and open `http://localhost:8181/ui`, `http://localhost:8082` and `http://localhost:8087` instead.

## macOS

Tunnel, in Terminal. Leave it open:

```bash
ssh -N -L 8181:localhost:8181 -L 8082:localhost:8082 -L 8087:localhost:8087 <user>@<server>
```

## Windows

Tunnel, in PowerShell. Leave it open:

```powershell
ssh -N -L 8181:localhost:8181 -L 8082:localhost:8082 -L 8087:localhost:8087 <user>@<server>
```

## Debian

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 8181:localhost:8181 -L 8082:localhost:8082 -L 8087:localhost:8087 <user>@<server>
```

## Fedora

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 8181:localhost:8181 -L 8082:localhost:8082 -L 8087:localhost:8087 <user>@<server>
```
