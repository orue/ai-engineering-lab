# Architecture

How the toolbox is put together. The containers are only the mechanism: each stack is a ready-made tool, and the runtime keeps them reproducible, isolated and easy to remove. The library that holds the stack catalog is `scripts/lib-ai-engineering-lab.sh`; [CLAUDE.md](../CLAUDE.md) has the full notes for contributors.

## Design in short

- **One catalog, many tools.** Every stack is described once, in `scripts/lib-ai-engineering-lab.sh`: tier, learning phase, RAM, dependencies, skills practiced, cloud equivalent. The menu, the dashboard, the recommendations and `./scripts/catalog.sh` all read it.
- **Two runtimes, one active.** Each stack is defined for Podman Quadlets and Docker Compose with the same names. Exactly one runtime is active; see [CONTAINER-RUNTIME.md](CONTAINER-RUNTIME.md).
- **The menu is the front door.** `ai-engineering-lab.sh` opens straight into a menu; every option is also a script you can run alone.
- **Everything is bash and YAML.** No build step, no package manager. You can read what runs on your server.
- **Settings live outside the repo.** `~/.config/containers/systemd/.env`, so `git pull` never conflicts.

## How a stack is deployed

Each stack is defined twice, with the same container, volume and network names: as Podman quadlets in `quadlets/<stack>/` and as a Docker Compose file in `compose/<stack>/`. The active runtime decides which one is deployed. See [docs/CONTAINER-RUNTIME.md](CONTAINER-RUNTIME.md) for how the two runtimes differ, how to install both and switch between them, what happens to the stacks and their data, how to remove a runtime, and how to update the runtime or upgrade Ubuntu.

### Podman Quadlets

Quadlets are systemd generator files that let you define containers as systemd units. Files placed in `~/.config/containers/systemd/` are automatically converted to systemd services.

- `.container` — defines a container (image, ports, volumes, env)
- `.volume` — defines a named volume
- `.network` — defines a Podman network

After placing quadlet files, reload and start:

```bash
systemctl --user daemon-reload
systemctl --user start ailab-postgres.service
```

### Docker Compose

Each stack's `compose.yaml` is copied to `~/.config/ai-engineering-lab/compose/<stack>/` and run as the compose project `<stack>`. A `.env` symlink there points at your settings file, which compose uses for both `env_file` and `${VAR}` values.

### Networking

Each stack runs on its own network, and containers another stack calls also join the shared `ailab-net`. Only explicitly published ports are reachable from outside the containers. Containers within a stack reach each other by container name.

### Data Persistence

All persistent data is stored in named volumes, kept by the runtime. Back them up with `scripts/backup.sh`; use a helper container rather than the volume's directory on disk, which isn't readable under rootful Docker.

### Auto-Start on Boot

With lingering enabled (`loginctl enable-linger $USER`, which the setup scripts turn on), Podman's units (`WantedBy=default.target`) and rootless Docker's daemon start at boot without logging in. Rootful Docker starts with the system, and the containers restart because of their `unless-stopped` policy.

## Project structure

```text
├── ai-engineering-lab.sh     # Entry point: the interactive menu
├── VERSION                   # Version shown by the menu and --version
├── README.md                 # Overview
├── CHANGELOG.md              # Notable changes per version
├── CONTRIBUTING.md           # How to work on the project
├── CODE_OF_CONDUCT.md        # Community standards
├── SECURITY.md               # Supported versions, reporting a vulnerability
├── CLAUDE.md                 # Architecture notes for contributors and coding agents
├── TODO.md                   # Ideas and planned work
├── .env.example              # Template for settings (copied to ~/.config/containers/systemd/.env)
├── cspell.json               # Spell-check word list
├── .github/                  # CI (ShellCheck, cspell, compose and quadlet checks, bats), issue forms, PR template
├── tests/                    # Unit tests (bats); see tests/TEST-PLAN.md
├── docs/                     # Guides; index in docs/README.md
│   ├── guides/               # Getting started, learning path, operating, troubleshooting, status, production limits
│   └── stacks/               # One guide per stack, plus the planned ones
├── examples/
│   ├── starter-pipeline/     # Ingest, transform, embed and ask, end to end
│   └── mcp-lab-server/       # A read-only MCP server over the lab's data and catalog
├── scripts/                  # install-<stack>.sh, setup, switch, backup, scan and the shared library
├── quadlets/<stack>/         # Podman definitions (+ shared/ for the ailab-net network)
├── compose/<stack>/          # Docker Compose definitions of the same stacks
├── configs/<stack>/          # Config files a stack needs beyond environment variables
├── images/                   # Images built on the server (JupyterLab, Pipelines) with locked package lists
└── assets/                   # Files an installer writes into a volume (the JupyterLab quickstart notebook)
```

Key scripts in `scripts/`:

| Script | Role |
|---|---|
| `lib-ai-engineering-lab.sh` | Stack catalog, runtime abstraction, UI helpers |
| `lib-server-profile.sh`, `lib-recommend.sh` | Server scan and what to install on a server |
| `lib-access.sh`, `lib-placement.sh`, `lib-s3.sh` | Publish address and passwords, multi-server placement, S3 settings |
| `setup-podman.sh`, `setup-docker.sh`, `switch-runtime.sh`, `uninstall-runtime.sh`, `update-runtime.sh`, `runtime-status.sh` | Runtime lifecycle |
| `install-<stack>.sh` | One installer per stack |
| `health.sh`, `update.sh`, `upgrade.sh`, `backup.sh`, `restore.sh`, `backup-schedule.sh` | Day-to-day operations |
| `destroy.sh`, `reset.sh`, `start-fresh.sh` | Removal |
| `setup-servers.sh`, `servers.sh`, `sync-servers.sh`, `migrate.sh` | Several servers |
| `scan-server.sh`, `catalog.sh`, `network-access.sh`, `ufw-setup.sh`, `upgrade-os.sh`, `install-gum.sh` | Host helpers |
