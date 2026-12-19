# Menu reference

`./ai-engineering-lab.sh` is the one entry point. Every option is also a script in `scripts/` that you can run on its own.

`./ai-engineering-lab.sh` on a fresh server, before anything is installed (plain menus; with [gum](https://github.com/charmbracelet/gum) the same options are an arrow-key list):

```text
╭─ ◆ AI-LAB ──────────────────────────────────────────────── v0.3.0 · 9ec7b48 ─╮
│ ┌─┐ ┬    ┬  ┌─┐┌┐   Host     srv1 · 192.168.1.10 · Ubuntu 24.04.1 LTS        │
│ ├─┤ │ ── │  ├─┤├┴┐           cpu ▰▱▱▱▱ 0%  mem ▰▱▱▱▱ 6%  disk ▰▱▱▱▱ 1%       │
│ ┴ ┴ ┴    ┴─┘┴ ┴└─┘  Runtime                                                  │
╰─────────────────────────────────────────────────── single server · up 4d 0h ─╯

  Checks

  Services

  What would you like to do?

  Stacks
    1) Install a stack
    2) Install all stacks for this server
    3) Remove a stack

  Services
    4) Health check
    5) Service URLs
    6) View service logs
    7) Restart a service
    8) Resource usage

  Maintenance
    9) Update containers
   10) Upgrade images to the latest versions
   11) Back up volumes
   12) Edit settings (.env)

  System
   13) Scan this server
   14) Set up multi-server mode
   15) Migrate a stack to another server
   16) Network access
   17) Firewall (UFW)
   18) Update Ubuntu packages

  Container runtime
   19) Set up runtime

  Danger zone
   20) ! Restore volumes from backup (destructive)
   21) ! Uninstall / Reset (destructive)
   22) ! Upgrade Ubuntu release (destructive)

  Help
   23) Help
   24) About / version

    h) Help    q) Quit

  Choose [1-24, h, q]:
```

Once a runtime is set up and stacks are installed, **Runtime**, **Checks** and **Services** fill in.

The header is pinned to the top of the terminal: the AI-LAB banner, **Host** and **Runtime** stay visible on every screen, including while menus, prompts and long command output scroll below them. On a terminal 80 columns or wider it is the banner in a rounded frame; narrower terminals, or a locale without UTF-8, get a compact one-line `AI-LAB` label instead. Either way it is 6 lines. The values are read live each time you return to the main menu.

```
╭─ ◆ AI-LAB ──────────────────────────────────────────────── v0.3.0 · 9ec7b48 ─╮
│ ┌─┐ ┬    ┬  ┌─┐┌┐   Host     srv1 · 192.168.1.10 · Ubuntu 24.04.1 LTS        │
│ ├─┤ │ ── │  ├─┤├┴┐           cpu ▰▱▱▱▱ 3%  mem ▰▱▱▱▱ 8%  disk ▰▰▱▱▱ 24%      │
│ ┴ ┴ ┴    ┴─┘┴ ┴└─┘  Runtime  ● Podman 4.9.3 (in use) · Docker 29.1.2         │
╰────────────────────────────────────────────────── single server · up 12d 4h ─╯
```

- **Top border**: the project version and git commit.
- **Host**: hostname, IP and OS, then CPU load, RAM and disk use as bars (green, yellow over 70%, red over 90%). The kernel is under **About / version**.
- **Runtime**: both runtimes. The active one comes first, marked `(in use)`, with a dot: green when it's reachable, yellow when it's installed but not responding, red when it's missing (the fix is under **Checks**). The other one follows, dimmed, with its version or `not installed`. Docker's mode (rootful/rootless) is shown when it fits. Empty before setup.
- **Bottom border**: the server mode (dimmed until servers are configured; "multi-server · *this server*" in multi-server mode) and uptime.

Below the pinned header, and scrolling with the rest of the screen:

- In multi-server mode, **Servers**: one block per server with its name, address, how many of its stacks are running and the RAM they are planned to use, then the stacks installed there with a state icon (running, partial, stopped, failed). Non-running stacks also carry their state as a word. This server's states are read live; the others are asked over SSH (kept for 90 seconds, so redrawing the menu stays quick). A server that doesn't answer says so and why (SSH as the registered user, or no current repo at its path). Below the servers, a line names each stack that runs on one server while the list has it on another (or none), or on several; **Correct the server list** then appears in the menu. In multi-server mode **Services** is not shown, since **Servers** replaces it; **Service URLs** still lists the ports.
- **Checks**: the active runtime ready, lingering, `.env`, gum, an unfinished runtime switch or removal, with a hint under anything that needs fixing. Empty when nothing is installed or configured.
- **Services**: a summary, a legend and every service installed on the active runtime with its state, read from `systemctl --user` (Podman) or `docker ps` (Docker). Empty when no stacks are installed. When states can't be read (Docker daemon stopped, no systemd user session) it says **unknown** and why.

With gum, use the arrow keys and Enter, and Esc to go back (Esc on the main menu quits). Without gum, type the option number. `b` goes back, `q` quits from any screen, and `h` shows help. Options marked **(destructive)** ask for confirmation first and can delete data.

| Group | Option | What it does |
|---|---|---|
| Stacks | Install a stack | Install or reinstall one stack. Stacks are listed as **Fits on this server**, **Over capacity** (asks before installing, and says why) and **Not supported here** (can't be picked), from the [server scan](SERVER-SCAN.md); nothing is recommended; in multi-server mode a second column says **installed on <server>** when another server already has the stack (asked over SSH when the menu opens; see [Reading the install menu](MULTI-SERVER.md#reading-the-install-menu)); above the list, a **room for new stacks** panel shows this server's RAM and disk as bars (installed stacks, free for new stacks, held back or kept free), what the lab uses right now, and **Can't run on this server** with one line per stack and why (for example, a GPU with 6 GB when 8 GB is needed); it offers to scan first, and lists them plainly if you decline. Before setup it first asks for the runtime (as **Set up runtime**); afterwards it uses the recorded one and stops if it's missing. |
| | Install all stacks for this server | A multi-select of the stacks assigned to this server, labelled as in **Install a stack** (in multi-server mode: Fits, Over capacity or Installed, after this server's RAM budget and what can't run here, plus the same **installed on <server>** column), with nothing pre-selected. It adds what the selection needs, shows the total against this server's RAM budget, asks before installing anything over capacity and installs in dependency order. Starts with the same runtime step. On a server with no stacks the header suggests it. |
| | Remove a stack | Remove one stack. Choose **Keep data** (volumes and images stay, so a reinstall picks the data back up) or **Delete everything** (also deletes its volumes and images). |
| Services | Health check | Table of each service's state, health check and port (`scripts/health.sh`). |
| | Service URLs | Web and network addresses of the installed services. |
| | View service logs | Last 50 log lines of a service, then optionally follow them live. |
| | Restart a service | Restart one service or all of them, for example after editing `.env`. |
| | Resource usage | Disk, memory, image and per-stack volume usage. |
| Maintenance | Update containers | Re-pull the pinned image versions and restart what changed (`scripts/update.sh`). |
| | Upgrade images to the latest versions | Look up the newest image versions, record them for this server in `~/.config/ai-engineering-lab/image-pins` (outside the repo, so `git pull` never conflicts), update the deployed stacks and restart. PostgreSQL's and MongoDB's versions aren't changed (`scripts/upgrade.sh`). |
| | Back up now | Save stack volumes as `.tar.gz` archives, a PostgreSQL SQL dump and your settings (`.env`, server list), and remove the oldest backups beyond the limit (`scripts/backup.sh`). |
| | Backup settings & schedule | Set where backups go, how many to keep, which stacks and extras they include, the days and times of the automatic backup, and an off-site copy on another machine over SSH. Shows the last result (`scripts/backup-schedule.sh`, `docs/BACKUP.md`). |
| | Edit settings (.env) | Open your `.env` in `$VISUAL`/`$EDITOR` (or nano/vim/vi). Creates it from the template if it doesn't exist. |
| System | Scan this server | Show this machine's CPU, memory, disk, GPU, OS, provider, network and installed stacks, and save them as its server profile. Needs no root. The header says when there is no scan or it is out of date (`scripts/scan-server.sh`, [docs/SERVER-SCAN.md](SERVER-SCAN.md)). |
| | Set up multi-server mode | Single- or multi-server mode and which stacks run on which server, with a placement proposed from a scan of each server (`scripts/setup-servers.sh`). |
| | Migrate a stack to another server | Move a stack and its data to another server over SSH (`scripts/migrate.sh`). |
| | Add, remove or check servers | Multi-server only: list the servers, ask each for its runtime, stacks and copy of the server list, or add and remove servers (`scripts/servers.sh`). |
| | Correct the server list | Multi-server only, and shown only when a stack runs on one server while the server list has it on another or none: updates the list to match, after asking (`scripts/servers.sh fix`). |
| | Sync server list | Multi-server only: copy this server's server registry to the other servers, e.g. after one couldn't be reached (`scripts/sync-servers.sh`). |
| | Network access | Choose where the stacks' ports answer: this server only, a private or Tailscale address, or every interface. Applying it installs the stacks again, which restarts them (`scripts/network-access.sh`). See [Security Notes](SECURITY-NOTES.md). |
| | Firewall (UFW) | Open or close the stack ports in UFW (`scripts/ufw-setup.sh`). |
| | Update Ubuntu packages | `apt update` + `apt upgrade` for the current release (security and bug fixes). Works with nothing installed; held packages, such as a pinned Docker version, stay held. |
| Container runtime | Runtime status | Shown once a runtime is installed. Podman and Docker side by side (installed, active, running, enabled at boot, containers, volumes, quadlet files), then checks: both running containers, the inactive one running or starting at boot, Podman's `podman-docker` shim, a `DOCKER_HOST` the lab didn't set. Changes nothing (`scripts/runtime-status.sh`). |
| | Set up runtime | Only before setup. Pick the runtime the stacks start on: Podman (Ubuntu's apt) or Docker (Docker's apt repo, rootful or rootless), and set it up (lingering, rootless setup, socket). An installed runtime is offered as the default and set up, not reinstalled. |
| | Install Podman / Install Docker | After setup, for whichever runtime isn't installed. Installs it alongside the active one, which stays active (`scripts/setup-podman.sh`, `scripts/setup-docker.sh`). |
| | Switch active runtime | Shown while both runtimes are installed. Lists the installed stacks and what will happen to them, then (after you type `SWITCH`): stops them on the current runtime, keeping its containers and volumes; makes the other runtime active; installs the same stacks there; copies each volume's data across (or starts fresh, if you choose); and checks every service. Then it stops the old runtime and disables it at boot (it stays installed) and recommends a reboot to clear its firewall rules. Rolls back to the previous runtime if anything fails or you press Ctrl+C. Logs every step (`scripts/switch-runtime.sh`, `--dry-run` to preview). See [docs/CONTAINER-RUNTIME.md](CONTAINER-RUNTIME.md#switching-the-active-runtime). |
| | Roll back unfinished switch | Shown only when a switch was interrupted (e.g. by a reboot). Stops what was started on the new runtime and brings the stacks back on the previous one (`scripts/switch-runtime.sh --rollback`). |
| | Make the other runtime active | Shown when the active runtime isn't installed but the other one is. Records the other one as active and offers to start stacks an earlier switch left stopped there (`scripts/switch-runtime.sh --activate <rt>`). |
| | Check / repair runtime | After setup. Check the active runtime and re-run its setup script. |
| | Update runtime packages | After setup. Update an installed runtime (it asks which when both are installed), or pin a Docker version (`scripts/update-runtime.sh`). |
| | Remove runtime | Completely uninstalls Podman or Docker (it asks which when both are installed): containers, images, volumes, networks, packages, data and config folders, apt source, network interfaces, firewall chains, units, and the system changes the project made. It shows what will go, then asks you to type the runtime's name (`podman` or `docker`). **Deletes all of the runtime's containers and data, including any created outside this project.** The active runtime is blocked while stacks are installed on it (switch them or use **Uninstall / Reset**). Removing the inactive one also deletes the stacks a switch left stopped there. Logs every step and verifies nothing is left. After the active runtime is removed, the menu offers to make the other installed runtime active; otherwise it goes back to **Set up runtime**. If it fails partway, running it again finishes the job (`scripts/uninstall-runtime.sh`). |
| Danger zone | Restore volumes from backup | Replace a stack's current data with a backup archive, after checking that the archive can be read (`scripts/restore.sh`). |
| | Uninstall / Reset | **Preview** lists, live, everything this project created on the server (services, containers, quadlet/compose and config files, volumes, networks, images, `ai-engineering-lab:` firewall rules, settings) and what's kept, without changing anything. **Uninstall / Reset** removes it all after you confirm and type `RESET`, then checks that nothing is left. Asks before deleting firewall rules and settings (backed up first). Also removes stacks a runtime switch left stopped on the inactive runtime. Keeps the runtimes (and the `RUNTIME=` record), gum, lingering, backups and anything the project didn't create. It stops before removing anything when the active runtime is installed but can't be queried. If the inactive one can't be started or queried, it names it and any stack definitions left there, removes the rest and ends in error (`scripts/reset.sh`, `--dry-run` to preview). **Remove leftovers** appears when the server still has deployed files of stacks this project no longer has (the header's Checks line flags them): it stops and removes their units, containers, networks and files, and offers to back their volumes up first, asks about each volume separately (`scripts/reset.sh --leftovers`). This includes deployments from before the `ailab-` names and the removed Caddy Proxy and Monitoring stacks. **Start fresh** (preview with `--dry-run`, which changes nothing) shows the installed stacks with their volumes and images, offers a backup of every volume, asks whether to **keep the data volumes (default) or delete them too**, removes every installed stack and the images the lab pulled (current and earlier versions'), installs the same stacks again and refreshes the dashboard. The runtime stays installed and active (`scripts/start-fresh.sh`). **Remove runtime** is the same option as under Container runtime. |
| | Upgrade Ubuntu release | Upgrade to the next Ubuntu release. Stops the stacks and reboots (`scripts/upgrade-os.sh`). |
| Help | Help / About / Quit | Describe each option, show the version and where settings are stored, or leave. Quitting leaves your services running. |

Options that need installed stacks (remove, logs, restart, URLs, update, upgrade, back up, restore, migrate) say so and return to the menu when there are none. Every other option works on a fresh server.

Every option is also a script in `scripts/` that you can run on its own. `scripts/destroy.sh` (remove stacks and their data, one or all installed ones; data kept with **Keep data** isn't touched by "destroy all") is available that way but isn't in the menu, because **Remove a stack** and **Reset lab** cover it.

Environment variables:

- `NO_COLOR=1` turns colors off. Colors are also off on `TERM=dumb` terminals and when output is piped.
- `AI_ENGINEERING_LAB_NO_GUM=1` uses the plain numbered menus even when gum is installed, and skips installing it on first start.
- `AI_ENGINEERING_LAB_NO_STICKY=1` lets the header scroll away instead of pinning it. It is never pinned when output isn't a terminal, the terminal can't set a scroll region, or it is shorter than 20 rows.

Pinning uses a terminal scroll region, which has a few side effects:

- Output that scrolls under the pinned header doesn't reach your terminal's scrollback.
- Resizing the window while a gum list or a long command is running can disturb the header until that finishes; it is then redrawn.
- Quitting, Ctrl+C and errors always restore normal scrolling.

### Multi-Server Deployments

The setup wizard can spread stacks across any number of servers. On the first server, pick **Create the server list** (once), enter the servers and choose where each stack runs; on the others, pick **Join** to copy that layout. **Leave multi-server mode** and **Remove a server** take servers back out. Every server keeps the same server registry, copied over SSH whenever it changes. The menu then shows which stacks belong to the current machine, and **Install all stacks for this server** installs only those. Reconfigure any time with `./ai-engineering-lab.sh --setup`. See [docs/MULTI-SERVER.md](MULTI-SERVER.md).
