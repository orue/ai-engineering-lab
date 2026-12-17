# Streaming from your computer

<!-- cspell:words kcat -->

Kafka UI: open `http://<server>:8086` in a browser. User `admin`, password `KAFKA_UI_PASSWORD` from `.env` on the server.

Kafka: point a client at `<server>:9092`. Kafka then tells the client which address to use; the installer prints it. If your computer can't reach that address, set `KAFKA_ADVERTISED_HOST` in `.env` to one it can and run `./scripts/install-streaming.sh` again.

Kafka Connect's REST API: `http://<server>:8083`.

Can't reach Kafka UI? Use the tunnel below and open `http://localhost:8086` instead. A tunnel doesn't work for Kafka itself, because of the address Kafka sends back.

## macOS

Read the Kafka UI password:

```bash
ssh <user>@<server> "grep ^KAFKA_UI_PASSWORD= ~/.config/containers/systemd/.env"
```

Try Kafka with kcat (from Homebrew). This lists the topics:

```bash
brew install kcat
kcat -b <server>:9092 -L
```

Tunnel for Kafka UI, in Terminal. Leave it open:

```bash
ssh -N -L 8086:localhost:8086 <user>@<server>
```

## Windows

Read the Kafka UI password, in PowerShell:

```powershell
ssh <user>@<server> "grep ^KAFKA_UI_PASSWORD= ~/.config/containers/systemd/.env"
```

There's no kcat package for Windows: use Kafka UI to look at topics, or a client library in your own code.

Tunnel for Kafka UI, in PowerShell. Leave it open:

```powershell
ssh -N -L 8086:localhost:8086 <user>@<server>
```

## Debian

Read the Kafka UI password:

```bash
ssh <user>@<server> "grep ^KAFKA_UI_PASSWORD= ~/.config/containers/systemd/.env"
```

Try Kafka with kcat (Debian and Ubuntu). This lists the topics:

```bash
sudo apt install kcat
kcat -b <server>:9092 -L
```

Tunnel for Kafka UI, in a terminal. Leave it open:

```bash
ssh -N -L 8086:localhost:8086 <user>@<server>
```

## Fedora

Read the Kafka UI password:

```bash
ssh <user>@<server> "grep ^KAFKA_UI_PASSWORD= ~/.config/containers/systemd/.env"
```

Try Kafka with kcat. This lists the topics:

```bash
sudo dnf install kcat
kcat -b <server>:9092 -L
```

Tunnel for Kafka UI, in a terminal. Leave it open:

```bash
ssh -N -L 8086:localhost:8086 <user>@<server>
```
