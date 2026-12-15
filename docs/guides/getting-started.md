# Getting started

**For:** everyone. Learners read it top to bottom. If you already run servers, skip to [First install](#first-install) and the [menu](#the-menu).

AI-LAB turns one Ubuntu server into a small data and AI platform: a database, object storage, a local language model, notebooks and a dashboard. You learn by running the same kinds of services you would meet at work, on hardware you control.

**What is a stack?** A group of containers that do one job together. The PostgreSQL stack is two containers: the database and a web tool to browse it. You install stacks one at a time from a menu.

**What is a container runtime?** The program that runs containers. AI-LAB supports Podman and Docker. You use one at a time.

## What you need

| Server RAM | What you can run |
|---|---|
| 16 GB | Full **Tier 1**: PostgreSQL, Object storage, LLM gateway, JupyterLab, Dashboard (about 12 GB by the catalog's estimates) |
| 8 GB | **Tier 1 lite**: a smaller model (`qwen3:1.7b`), no JupyterLab |
| 4 GB | PostgreSQL, Object storage and the Dashboard, with no model |

The exact thresholds are 15 GB, 6 GB and 3 GB of machine RAM, so a "16 GB" server fits the full Tier 1. The RAM figures are estimates, not measurements.

- **OS:** Ubuntu 24.04 LTS or newer. Other distributions and macOS are not supported.
- **Access:** a normal user with `sudo`, and `git`. You work over SSH.
- **GPU:** not needed. An NVIDIA GPU speeds up the model if the container toolkit is set up.
- **CPU:** x86_64 or arm64. Tier 1 images exist for both, but arm64 has not been tested.

## Podman or Docker?

| | Podman | Docker |
|---|---|---|
| Default in AI-LAB | Yes | No |
| Runs as | your user (rootless), under systemd | root, or your user (rootless) |
| Services are | systemd units (`systemctl --user …`) | containers (`docker …`) |
| Tested on a real server | **No** | Yes (rootless: no) |

If you want what has been tested, choose **Docker**. Podman is the project default, but its path has not been run on a real server yet. See [status](status.md).

Both can be installed. Only one is *active* and running. Switching later is possible and moves your data: see [Operating the lab](operating-the-lab.md).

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

The menu opens straight away, even on a bare server. Then:

1. **Container runtime → Set up runtime.** Pick Docker or Podman. This installs it and asks for your `sudo` password.
2. **Install all stacks for this server.** Press Enter on the pre-selected Tier 1 (the menu offers to scan the server first and preselects what fits). Stacks install in dependency order: PostgreSQL, Object storage, LLM gateway, JupyterLab, Dashboard.
3. **Service URLs.** It lists where each service answers.

Passwords and keys are generated into `~/.config/containers/systemd/.env` on first install. You do not need to edit that file first. The PostgreSQL and CloudBeaver passwords start as `changeme_` in the template. The installer replaces a missing or `changeme_` value with a generated one, but only while the service has no data yet.

**Slow steps to expect:**
- JupyterLab builds its image on your server and downloads several gigabytes.
- The LLM gateway pulls the model once, which takes a few minutes.

### Success looks like

- Each installer ends with a green "installed" message.
- **Health check** in the menu lists every service as running.
- `http://<server>:8090` shows the Dashboard.

Replace `<server>` with the server's IP address. If the page does not open from your computer, go to [Accessing the lab](accessing-the-lab.md). The usual cause is the publish address or a firewall, not a broken install.

## What you have now

| Stack | Guide | URL | Verified |
|---|---|---|---|
| PostgreSQL + CloudBeaver | [postgres](../stacks/postgres.md) | `:8978` (database on `:5432`) | Docker |
| Object storage (Garage) | [object-storage](../stacks/object-storage.md) | `:3900` (S3 API) | Docker |
| LLM gateway | [llm](../stacks/llm.md) | `:4000` | Docker |
| JupyterLab | [jupyter](../stacks/jupyter.md) | `:8888` | Docker |
| Dashboard | [dashboard](../stacks/dashboard.md) | `:8090` | Docker |

"Verified" means someone ran it on a real server. The full table, including the stacks not yet verified, is in [status](status.md).

## The menu

The menu is the main way to use the lab. Arrow keys and Enter move, Esc goes back, `q` quits. Without the optional `gum` tool you type option numbers instead. Quitting leaves your services running.

| You want to | Menu option |
|---|---|
| Add a stack | Install a stack |
| See what runs | Health check, Service URLs |
| Read logs | View service logs |
| Restart after editing settings | Restart a service |
| Change passwords or settings | Edit settings (.env) |
| Remove a stack | Remove a stack (**Keep data** or **Delete everything**) |
| Save your data | Back up now |

The full list is the [Menu reference](../../README.md#menu-reference). Options marked **(destructive)** ask before deleting anything.

Every option is also a script in `scripts/`. For example, `./scripts/health.sh` is the health check.

## Where things live

| What | Where |
|---|---|
| Settings and secrets | `~/.config/containers/systemd/.env` (never commit it) |
| Which runtime is active | `RUNTIME=` in `.ai-engineering-lab.conf` in the repo folder |
| Deployed definitions (Podman) | `~/.config/containers/systemd/` |
| Deployed definitions (Docker) | `~/.config/ai-engineering-lab/compose/<stack>/` |
| Your data | container volumes named `ailab-…` |

## If something fails

- Read the message the installer printed. Most say what to do next.
- Check [Troubleshooting](troubleshooting.md).
- Otherwise collect the output of `./scripts/health.sh` and, for Podman, `journalctl --user -xeu <service>` or, for Docker, `docker logs <container>`, and open an issue.

## Next

- [Learning path](learning-path.md): what to do with the lab, in order.
- A stack guide, from the table above.
- [Accessing the lab](accessing-the-lab.md) from your computer.
- Running this for real work: read [Known limits for production](production-limits.md) first.
