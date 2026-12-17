# The whole lab from your computer

Every service you can reach, and how to get there from a Mac, a Windows PC or a Linux desktop. With several servers, each service is on the server it's installed on.

| Service | Address |
|---|---|
| Dashboard | `http://<server>:8090` |
| pgAdmin | `http://<server>:5050` |
| PostgreSQL | `<server>:5432` |
| JupyterLab | `http://<server>:8888` |
| LiteLLM | `http://<server>:4000/v1` |
| Garage S3 | `http://<server>:3900` |
| Langfuse | `http://<server>:3001` |
| Airflow | `http://<server>:8085` |
| Grafana | `http://<server>:3000` |
| Metabase | `http://<server>:3002` |
| n8n | `http://<server>:5678` |
| Open WebUI | `http://<server>:8080` |
| Qdrant | `http://<server>:6333/dashboard` |
| MongoDB | `<server>:27017` |
| Kafka | `<server>:9092` |
| Kafka UI | `http://<server>:8086` |
| MLflow | `http://<server>:5000` |
| Forgejo | `http://<server>:3003`, SSH on 2222 |
| Lakekeeper | `http://<server>:8181/ui` |
| Trino | `http://<server>:8082` |
| Spark UI | `http://<server>:8087` |
| ZenML | `http://<server>:8237` |

On the same network, open these directly. From elsewhere, or when the lab only listens on the server itself, use an SSH tunnel and put `localhost` in place of `<server>`. More in [Accessing the lab](../guides/accessing-the-lab.md).

The commands for each stack are in its own guide. The Windows, Debian and Fedora commands haven't been tried on a real machine yet.

## macOS

All ports in one tunnel. Leave out the ones for stacks this server doesn't have:

```bash
ssh -N -L 8090:localhost:8090 -L 5050:localhost:5050 -L 5432:localhost:5432 -L 8888:localhost:8888 -L 4000:localhost:4000 -L 3900:localhost:3900 -L 3001:localhost:3001 -L 8085:localhost:8085 -L 3000:localhost:3000 <user>@<server>
```

Check one port:

```bash
nc -vz <server> 8090
```

If a browser says `ERR_ADDRESS_UNREACHABLE` but Terminal works, allow the app under **System Settings → Privacy & Security → Local Network**.

## Windows

Windows 10 and 11 include `ssh`. All ports in one tunnel, in PowerShell. Leave out the ones for stacks this server doesn't have:

```powershell
ssh -N -L 8090:localhost:8090 -L 5050:localhost:5050 -L 5432:localhost:5432 -L 8888:localhost:8888 -L 4000:localhost:4000 -L 3900:localhost:3900 -L 3001:localhost:3001 -L 8085:localhost:8085 -L 3000:localhost:3000 <user>@<server>
```

Check one port:

```powershell
Test-NetConnection <server> -Port 8090
```

`TcpTestSucceeded : True` means it's reachable.

If `ssh` says a local port is unavailable, something on your PC already uses it. Change the first number: `-L 15432:localhost:5432`, then connect to 15432.

## Debian

Desktops usually have `ssh` already. If not, install `openssh-client` with `apt`. All ports in one tunnel. Leave out the ones for stacks this server doesn't have:

```bash
ssh -N -L 8090:localhost:8090 -L 5050:localhost:5050 -L 5432:localhost:5432 -L 8888:localhost:8888 -L 4000:localhost:4000 -L 3900:localhost:3900 -L 3001:localhost:3001 -L 8085:localhost:8085 -L 3000:localhost:3000 <user>@<server>
```

Check one port:

```bash
sudo apt install netcat-openbsd
```

```bash
nc -vz <server> 8090
```

## Fedora

Desktops usually have `ssh` already. If not, install `openssh-clients` with `dnf`. All ports in one tunnel. Leave out the ones for stacks this server doesn't have:

```bash
ssh -N -L 8090:localhost:8090 -L 5050:localhost:5050 -L 5432:localhost:5432 -L 8888:localhost:8888 -L 4000:localhost:4000 -L 3900:localhost:3900 -L 3001:localhost:3001 -L 8085:localhost:8085 -L 3000:localhost:3000 <user>@<server>
```

Check one port:

```bash
sudo dnf install nmap-ncat
```

```bash
nc -vz <server> 8090
```
