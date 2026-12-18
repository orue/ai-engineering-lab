# Getting started

AI-LAB turns one Ubuntu server into a small data and AI platform: a database, object storage, a local language model, notebooks and a dashboard. You learn by running the kind of services you'd meet at work, on a machine you control.

This page is for anyone installing the lab for the first time. No container experience needed.

A **container** is a packaged program that runs apart from the rest of the server. Its data lives in a **volume**, which stays when the container is replaced. A **stack** is a group of containers that do one job. The PostgreSQL stack is two: the database and a web tool to browse it. You install stacks from a menu.

## What you need

- Ubuntu 24.04 LTS or newer. Other systems aren't supported.
- A normal user with `sudo` (the right to run administrator commands), and `git`. You work over SSH, a remote terminal.
- x86_64 or arm64 (arm64 is untested). No GPU (graphics card) needed.

| Server RAM | What fits (about) |
|---|---|
| 16 GB | PostgreSQL, Object storage, LLM gateway, JupyterLab and the Dashboard (about 12 GB) |
| 8 GB | The same with a smaller model (`qwen3:1.7b`) and no JupyterLab |
| 4 GB | PostgreSQL, Object storage and the Dashboard, no model |

The real cut-offs are 15, 6 and 3 GB, and the RAM figures are estimates.

## Podman or Docker

Podman is the project default and runs rootless under systemd. Docker runs as root or rootless. Both can be installed, but only one runs at a time.

If you want what's actually been tested, pick **Docker**. The Podman path hasn't been run on a real server yet ([status](status.md)). You can switch later and your data moves with you ([Operating the lab](operating-the-lab.md#switch-runtime)).

## First install

On the server, as your normal user:

```bash
git clone https://github.com/orue/ai-engineering-lab.git
```

```bash
cd ai-engineering-lab
```

```bash
./ai-engineering-lab.sh
```

The menu opens right away, even on a bare server. Then:

1. **Container runtime → Set up runtime.** Pick Docker or Podman. It asks for your `sudo` password.
2. **Install all stacks for this server.** Pick the stacks you want (PostgreSQL, Object storage, the LLM gateway, JupyterLab and the Dashboard make a good first set). Stacks install in dependency order.
3. **Service URLs** shows where everything is.

Passwords and keys are generated into `~/.config/containers/systemd/.env`, so you don't need to edit it first. The PostgreSQL and pgAdmin passwords start as `changeme_` in the template. The installer replaces them, but only while the service has no data yet.

Two steps are slow. JupyterLab builds its image on your server and downloads several gigabytes. The LLM gateway pulls its model once, which takes a few minutes.

You're done when each installer ends with a success message, **Health check** shows a green dot and ✓ marks for each service, and `http://<server>:8090` shows the Dashboard. If a page won't open from your computer, read [Accessing the lab](accessing-the-lab.md) before suspecting the install.

## What you have now

| Stack | Guide | Port |
|---|---|---|
| PostgreSQL + pgAdmin | [postgres](../stacks/postgres.md) | 5432, 5050 |
| Object storage | [object-storage](../stacks/object-storage.md) | 3900 |
| LLM gateway | [llm](../stacks/llm.md) | 4000 |
| JupyterLab | [jupyter](../stacks/jupyter.md) | 8888 |
| Dashboard | [dashboard](../stacks/dashboard.md) | 8090 |

All five are verified on Docker. [Status](status.md) lists everything else.

## The menu

Arrow keys and Enter move, Esc goes back, `q` quits. Without the optional `gum` tool you type option numbers. Quitting leaves services running.

The options you'll use most: **Install a stack**, **Health check**, **Service URLs**, **View service logs**, **Edit settings (.env)**, **Remove a stack** (keep data or delete everything) and **Back up now**. Options marked destructive ask before deleting. The full list is in the [Menu reference](../MENU.md). Each option is also a script in `scripts/`; `./scripts/health.sh` is the health check.

## Where things live

| What | Where |
|---|---|
| Settings and secrets | `~/.config/containers/systemd/.env` (never commit it) |
| Active runtime | `RUNTIME=` in `.ai-engineering-lab.conf` |
| Deployed definitions | `~/.config/containers/systemd/` (Podman), `~/.config/ai-engineering-lab/compose/<stack>/` (Docker) |
| Your data | volumes named `ailab-…` |

## If it fails

Read the installer's message first. Most say what to do. Then try [Troubleshooting](troubleshooting.md).

## Next

[Learning path](learning-path.md) for what to do with the lab. [Accessing the lab](accessing-the-lab.md) to reach it from your computer. If you plan to run this for real work, read [Known limits for production](production-limits.md) first.
