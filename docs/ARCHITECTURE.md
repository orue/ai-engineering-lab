# Architecture

How the toolbox is put together. The containers are only the mechanism: each stack is a ready-made tool, and the runtime keeps them reproducible, isolated and easy to remove. The library that holds the stack catalog is `scripts/lib-ai-engineering-lab.sh`; [DEVELOPER-REFERENCE.md](DEVELOPER-REFERENCE.md) has the internals for contributors, and [CLAUDE.md](../CLAUDE.md) the project rules.

## Design in short

- **One catalog, many tools.** Every stack is described once, in `scripts/lib-ai-engineering-lab.sh`: learning phase, RAM, dependencies, skills practiced, cloud equivalent. The menu, the dashboard, the capacity labels and `./scripts/catalog.sh` all read it.
- **Docker Compose.** Every stack is a compose project with `ailab-` names, on rootful or rootless Docker; see [CONTAINER-RUNTIME.md](CONTAINER-RUNTIME.md).
- **The menu is the front door.** `ai-engineering-lab.sh` opens straight into a menu; every option is also a script you can run alone.
- **Everything is bash and YAML.** No build step, no package manager. You can read what runs on your server.
- **Settings live outside the repo.** `~/.config/containers/systemd/.env`, so `git pull` never conflicts.

## How a stack is deployed

Each stack is a Docker Compose file in `compose/<stack>/`, with `ailab-` container, volume and network names. See [docs/CONTAINER-RUNTIME.md](CONTAINER-RUNTIME.md) for setting up, checking, updating and removing Docker, and for upgrading Ubuntu.

### Docker Compose

Each stack's `compose.yaml` is copied to `~/.config/ai-engineering-lab/compose/<stack>/` and run as the compose project `<stack>`. A `.env` symlink there points at your settings file, which compose uses for both `env_file` and `${VAR}` values.

### Networking

Each stack runs on its own network, and containers another stack calls also join the shared `ailab-net`. Only explicitly published ports are reachable from outside the containers. Containers within a stack reach each other by container name.

### Data Persistence

All persistent data is stored in named volumes, kept by the runtime. Back them up with `scripts/backup.sh`; use a helper container rather than the volume's directory on disk, which isn't readable under rootful Docker.

### Auto-Start on Boot

Rootful Docker starts with the system. Rootless Docker's daemon starts at boot without a login when lingering is enabled (`loginctl enable-linger $USER`, which the setup script turns on). Either way Docker restarts the containers by their `unless-stopped` policy. There is no ordering between stacks.

## Project structure

```text
├── ai-engineering-lab.sh     # Entry point: the interactive menu
├── VERSION                   # Version shown by the menu and --version
├── README.md                 # Overview
├── CHANGELOG.md              # Notable changes per version
├── CONTRIBUTING.md           # How to work on the project
├── CODE_OF_CONDUCT.md        # Community standards
├── SECURITY.md               # Supported versions, reporting a vulnerability
├── CLAUDE.md                 # Project rules and commands for contributors and coding agents
├── TODO.md                   # Ideas and planned work
├── .env.example              # Template for settings (copied to ~/.config/containers/systemd/.env)
├── cspell.json               # Spell-check word list
├── .github/                  # CI (ShellCheck, cspell, compose checks, bats), issue forms, PR template
├── tests/                    # Unit tests (bats); see tests/TEST-PLAN.md
├── docs/                     # Guides; index in docs/README.md
│   ├── DEVELOPER-REFERENCE.md  # Internals: menu, library, runtime layer, dashboard, registry
│   ├── guides/               # Getting started, learning path, operating, troubleshooting, status, production limits
│   └── stacks/               # One guide per stack, plus the planned ones
├── examples/
│   ├── starter-pipeline/     # Ingest, transform, embed and ask, end to end
│   └── mcp-lab-server/       # A read-only MCP server over the lab's data and catalog
├── scripts/                  # install-<stack>.sh, setup, backup, scan and the shared library
├── compose/<stack>/          # Docker Compose definition of each stack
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
| `setup-docker.sh`, `uninstall-runtime.sh`, `update-runtime.sh` | Docker lifecycle |
| `install-<stack>.sh` | One installer per stack |
| `health.sh`, `update.sh`, `upgrade.sh`, `backup.sh`, `restore.sh`, `backup-schedule.sh` | Day-to-day operations |
| `destroy.sh`, `reset.sh`, `start-fresh.sh` | Removal |
| `setup-servers.sh`, `servers.sh`, `sync-servers.sh`, `migrate.sh` | Several servers |
| `scan-server.sh`, `catalog.sh`, `network-access.sh`, `ufw-setup.sh`, `upgrade-os.sh`, `install-gum.sh` | Host helpers |
