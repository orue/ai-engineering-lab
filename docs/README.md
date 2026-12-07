# Documentation

Guides for running the lab. Start with the project [README](../README.md) for installing, the menu, updating, troubleshooting and uninstalling.

## Container runtime

| Guide | What it covers |
|---|---|
| [CONTAINER-RUNTIME.md](CONTAINER-RUNTIME.md) | Podman or Docker: why only one runs at a time, checking both with runtime status, switching the active runtime with the stacks and their data, what doesn't carry over and moving data by hand, Docker and UFW, troubleshooting, removing a runtime, and updating the runtime or upgrading Ubuntu |
| [INSTALL-PODMAN.md](INSTALL-PODMAN.md) | Installing Podman 4.9+ with rootless support and Quadlet integration, with `./scripts/setup-podman.sh` or step by step |
| [AUTO-UPDATE.md](AUTO-UPDATE.md) | Updating images automatically with `podman auto-update` and a systemd timer (Podman only) |

## Access and networking

| Guide | What it covers |
|---|---|
| [LAN-ACCESS.md](LAN-ACCESS.md) | Reaching the services from a Mac on the same network, without tunnels or a VPN |
| [REMOTE-ACCESS.md](REMOTE-ACCESS.md) | Reaching the services from outside your network: SSH tunnels and VPN |
| [HTTPS-SETUP.md](HTTPS-SETUP.md) | The Caddy Proxy stack: one HTTPS port with a subdomain per service, and trusting its certificate authority |
| [CONTAINER-NETWORKING.md](CONTAINER-NETWORKING.md) | How containers reach each other within a stack, across stacks and across servers |
| [MULTI-SERVER.md](MULTI-SERVER.md) | Spreading the stacks across several servers on your LAN |

## Operations

| Guide | What it covers |
|---|---|
| [SERVER-SCAN.md](SERVER-SCAN.md) | What the server scan detects, the profile it saves and when it is out of date |
| [OBJECT-STORAGE.md](OBJECT-STORAGE.md) | The lab's Garage or your own S3-compatible provider, the `S3_*` settings and using them from notebooks |
| [BACKUP.md](BACKUP.md) | What a backup holds, every backup setting, the scheduled backup (days and times), an off-site copy over SSH, and rebuilding a lost server |
| [LOG-MANAGEMENT.md](LOG-MANAGEMENT.md) | Viewing container logs, and cleaning up and limiting the journal's disk use |

## Project

- [CHANGELOG.md](../CHANGELOG.md): notable changes per version.
- [CONTRIBUTING.md](../CONTRIBUTING.md): how to work on the project.
- [SECURITY.md](../SECURITY.md): supported versions and how to report a security problem.
