# Multi-Server Deployment

This guide covers deploying AI-LAB containers across multiple servers on your LAN.

> **Single-server setup?** You can run everything on one machine — just run `./ai-engineering-lab.sh`. Without a server configuration it assumes a single server.

## The server registry

One file, `~/.config/ai-engineering-lab/servers`, lists every server and which stack runs on which. Every server keeps an identical copy:

```text
serial 7
server alpha 10.0.0.1 ops /home/ops/ai-engineering-lab
server beta 10.0.0.2 ops /home/ops/ai-engineering-lab
server gamma 10.0.0.3 ops /home/ops/ai-engineering-lab
stack postgres beta
stack llm gamma
stack dashboard alpha
```

Each `server` line holds a name, the address the other servers reach it on, the SSH user and the repo path on that server. A stack runs on at most one server. Which server *this* machine is (`THIS_SERVER=`) stays in `.ai-engineering-lab.conf`.

There is no primary server: any server can change the registry. Before a change is saved (**Set up multi-server mode**, **Migrate a stack to another server**, **Add, remove or check servers**), every other server is asked for its copy, and the change is refused if one has a newer copy, or a different one with the same serial, so it can never overwrite a change made elsewhere. A server that can't be reached is only noted. Saving raises the `serial` and copies the registry to every other server over SSH. Each server then updates `POSTGRES_HOST` in its `.env` and refreshes its Dashboard. A server takes a copy only if the serial is higher than its own, so an old copy never replaces a newer one. A different copy with the *same* serial (changed on two servers at once) is refused. To settle it, run `./scripts/sync-servers.sh --force` on the server whose list is right: it becomes the list on every server, and changes made only on the other copy are lost.

A server that can't be reached keeps its old copy. The menu names it under the server list; run **Sync server list** (`./scripts/sync-servers.sh`) once it's back. `./scripts/sync-servers.sh --check` compares every server's copy without changing anything.

Copying needs key-based SSH from each server to the others (setup puts the keys in place, see [SSH keys](#ssh-keys)), and the repo cloned at the listed path, up to date with `sync-servers.sh`.

Older versions kept the layout in `.ai-engineering-lab.conf` (`SERVER_COUNT`, `SERVER_<n>_*`), separately on each server. Those still work until you run **Set up multi-server mode** once on any server: it asks for the SSH details the old layout lacks, writes the registry and copies it to the others.

## Setup

### Which option, when

| Option | Use it | Don't use it |
|---|---|---|
| **Create the server list** | Once, on the first server. You enter every server and place the stacks. | On a second server: it would start a separate list. |
| **Join a server list that already exists** | On every other server, after the list exists. | On the first server. |
| **Place stacks on the servers** | On any listed server, to place stacks not placed yet or change the assignment. | To move an installed stack: use Migrate a stack. |
| **Remove a server from the list** | A server is retired or gone. | While stacks are still placed on it and it's alive: migrate them first. |
| **Leave multi-server mode** | This machine should run alone again. | To remove a different server: use Remove a server. |

### Adding a second server to a single one

Your current server is the "first server" below. Stacks already installed on it stay where they are, with their data: the proposed placement keeps them there. To move one afterwards, use **Migrate a stack to another server**. `git pull` on both servers first, so they run the same version.

### First server

1. Install Docker (`./scripts/setup-docker.sh`), clone the repo and copy `.env.example` to `~/.config/containers/systemd/.env` (fill in the passwords).
2. Run `./ai-engineering-lab.sh --setup` and choose **Multi-server — create the server list**.
3. Enter this machine's name, address, SSH user and repo path, then the same for every other server (any number, 2 to 64).
4. Accept the proposed placement, change it, or choose the server for each stack yourself.

Before saving, setup offers to set up SSH with each server that answers. The registry is then saved and copied to the servers that are already reachable. The others get it when they join.

### Every other server

1. Install Docker, clone the repo and set up `.env` as above.
2. Run `./ai-engineering-lab.sh --setup` and choose **Multi-server — join a server list that already exists**.
3. Give the address, SSH user and repo path of a server that has the registry, then pick which listed server this machine is. Setup then sets up SSH with every other listed server.

### SSH keys

Every server must log in to every other one with a key, without a password. **Join**, **create the server list**, **place stacks** and **add a server** check this and offer to fix it:

- **From this machine to the other:** creates a key if you have none and runs `ssh-copy-id`. You type the other account's password once.
- **From the other back to this one:** adds its public key to `~/.ssh/authorized_keys` here (it asks first), and records this machine's host key there. No password needed. A key is created there if it has none.

Keys are created without a passphrase. If a server refuses password logins, `ssh-copy-id` can't work: add the public key to its `~/.ssh/authorized_keys` yourself.

### Proposed placement

**Set up multi-server mode** offers to scan every server over SSH (`scripts/scan-server.sh --profile` there; the answers are kept in `~/.config/ai-engineering-lab/server-profiles/`) and to propose where each stack goes:

1. A stack installed on a server, or already placed in the registry, stays there. (**Spread the stacks that aren't installed yet** ignores the registry and keeps only the installed ones.)
2. The others are placed largest first, only on a server that supports them and has the CPUs, RAM and disk left (the same budget as the install menus, see [SERVER-SCAN.md](SERVER-SCAN.md)).
3. Among those: a server with an NVIDIA GPU for the stacks that use one, then the server with the largest share of its own RAM budget still free once the stack is on it. Servers therefore fill up evenly in proportion to their size, and the list shows for each stack where it goes and how much room that leaves.

You then accept it, change it stack by stack, put the stacks not yet placed on one server, or spread the ones that aren't installed yet over all the servers again. A server that can't be scanned (not reachable, or its repo is older) gets nothing new. If a scan can't tell which stacks a server has installed, it says so: check those placements. The RAM figures are estimates.

### Reading the install menu

The menu asks the other servers over SSH what they have installed each time **Install a stack** or **Install all stacks for this server** opens, so it takes a moment. They need a current checkout (`git pull`) to answer.

In multi-server mode **Install a stack** recommends nothing and doesn't say where a stack should go. It shows this server's RAM budget, how much the installed stacks use and how much is free, then lists every stack that can run here with a label and, when another server has it, where:

- **Fits**: it fits in the RAM this server has left.
- **Over capacity**: installing it would exceed what this server can run.
- **Installed**: already here.
- **installed on <server>**, in a second column: that server already has the stack installed (running or not), found by asking it over SSH when the menu opens. Nothing is shown for a stack no other server has. A server that doesn't answer is named above the list.

Above the list, a panel shows this server's RAM and disk as bars: the installed stacks, what is free for new ones, and what is held back for the system (RAM) or kept free (disk). "In use right now" is the lab's measured use from the last scan; the installed-stacks figure is the planning estimate, so the two differ. The budget comes from the machine's total RAM, so two servers with the same hardware show the same budget whatever is installed. The disk bar spans the installed stacks plus free space, because the scan doesn't record total disk size.

Stacks this machine can't run at all (architecture, GPU, disk) are listed under **Can't run on this server**, one line each with the reason, such as `needs an NVIDIA GPU; this server has none` or `needs an NVIDIA GPU with 8 GB of memory; this server's GPU has 6 GB`. Picking an **Over capacity** stack shows a warning first (this server may run out of memory, or the stack and the ones already running may slow down or be stopped) and asks before installing.

### The server list follows installs

The server list says which server each stack is placed on, and `update.sh` and `upgrade.sh` skip stacks placed elsewhere. So **Install a stack** keeps the list right. After asking the server the list names (a fresh check each time):

- **The list has it here, or doesn't have it:** nothing to ask. A stack not on the list is added for this server once the installer succeeds.
- **The list has it on another server, where it isn't installed:** it says so, warns that the stack starts here without any data that may have been kept there, and asks to install it here and update the list. The list changes only after the installer succeeds.
- **The other server has it installed:** choose Cancel (the default), or install a separate copy here. To move it with its data, use **Migrate a stack to another server** in that server's menu. A separate copy leaves the list as it is: updates here skip the copy and other stacks use the one on the other server.
- **The other server doesn't answer:** it says it couldn't check, asks **Install anyway?** and leaves the list. Run `./scripts/servers.sh fix` later.

Before a change to the list, the other servers' copies are checked as for any list change: a newer copy elsewhere cancels the install. If the install worked but the list update failed, the menu says so; run `./scripts/servers.sh fix`. Running an installer directly (`./scripts/install-<stack>.sh`) never changes the list: it prints a note, and `servers.sh fix` updates the list afterwards.

**Remove a stack → Delete everything** (and `destroy.sh`) takes a fully removed stack off the list when the list places it on this server. **Keep data** leaves the entry, since the data is still here. A failed list update only warns: the removal is done.

The other servers' load is in **Set up multi-server mode → place stacks**, where **RAM planned per server** shows each server's budget against what is placed on it (this server uses its own scan; a missing one is fetched over SSH).

### Then, on each server

Install the stacks: **Install all stacks for this server** installs only the ones placed on it. Start with the server that runs PostgreSQL, then object storage, the LLM gateway and the rest. Before that, check the [firewall rules](#firewall-rules): a service another server calls can't publish on `127.0.0.1` only.

### Secrets shared between servers

Each server has its own `.env`, and the installers generate any secret that's missing there. When two stacks that talk to each other are on different servers, copy these from the first server's `.env` (`~/.config/containers/systemd/.env`) to the other one, then run the installer there (again):

| Copy | From the server running | To the server running |
|------|--------------------------|------------------------|
| `LITELLM_MASTER_KEY` | LLM gateway | JupyterLab, Pipelines, Open WebUI |
| `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` | Object storage | JupyterLab, Langfuse, Lakehouse, MLflow, ZenML |
| `LANGFUSE_PUBLIC_KEY`, `LANGFUSE_SECRET_KEY`, `LANGFUSE_HOST` | Langfuse | LLM gateway |

### Databases when PostgreSQL is on another server

Installers create their databases only when PostgreSQL runs on the same server. Otherwise they warn and carry on, and the service can't connect until you create them:

| Stack | Role and database | Password: in that stack's `.env` |
|-------|-------------------|----------------------------------|
| LLM gateway | `litellm` | `LITELLM_DB_PASSWORD` |
| Langfuse | `langfuse` | `LANGFUSE_DB_PASSWORD` |
| Pipelines | `airflow` | `PIPELINES_DB_PASSWORD` |
| Pipelines | `lab` | `LAB_DB_PASSWORD` |
| Forgejo | `forgejo` | `FORGEJO_DB_PASSWORD` |
| Lakehouse | `lakekeeper` | `LAKEKEEPER_DB_PASSWORD` |
| Metabase | `metabase` | `METABASE_DB_PASSWORD` |
| MLflow | `mlflow` | `MLFLOW_DB_PASSWORD` |
| n8n | `n8n` | `N8N_DB_PASSWORD` |

Run the installer once so it generates the password. Then, on the PostgreSQL server, open `psql` (`POSTGRES_USER` instead of `postgres` if you changed it):

```bash
docker exec -it ailab-postgres psql -U postgres
```

For each row, with the name and password from the table:

```sql
CREATE ROLE litellm WITH LOGIN PASSWORD 'the-password';
CREATE DATABASE litellm OWNER litellm;
```

The `lab` database also needs pgvector: `\c lab`, then `CREATE EXTENSION IF NOT EXISTS vector;`. Run the installer again afterwards. Streaming needs a replication role and a server setting instead, and ZenML may need its bucket created on the object storage server: both installers print the commands.

### Changing the layout

- **Place a stack that isn't placed yet:** **Set up multi-server mode → Multi-server — place stacks on the servers**, on any server.
- **Move a stack with its data:** **Migrate a stack to another server**, on the server that runs it. The registry is updated and copied to every server.
- Changing a placed stack's server in **Set up multi-server mode** only changes the record, so it is refused for a stack installed on this machine.
- **Add a server:** **Add, remove or check servers → Add a server**, or `./scripts/servers.sh add <name> <address> [--user <ssh user>] [--repo <path>]`. The new server must already have the repo cloned (current `git pull`) and accept key-based SSH from this one; it gets the list right away and knows which server it is. With three or more servers, also run **Join** on the new one: adding it only sets up SSH keys with the server you add it from, and **Join** sets them up with the rest. `--force` adds one that can't be reached yet; run **Sync server list** once it can. Then place stacks on it and install them there.
- **Remove a server:** **Add, remove or check servers → Remove a server**, or `./scripts/servers.sh remove <name>`, from any *other* server. It's refused while stacks are placed on the server: migrate them first. If the server is gone for good, `--unplace` (or confirming in the menu) takes its stacks off the list instead; their data stays on that server. The removed server keeps its old copy, which the others refuse; if it's still in use, choose **Set up multi-server mode → Leave multi-server mode** on it.
- **Check every server:** `./scripts/servers.sh status` asks each one for its runtime, its stacks' states and its copy of the list, and flags a stack running on a server it isn't placed on (for example one a migration left behind).
- **Correct the server list:** `./scripts/servers.sh fix` (menu: **Correct the server list**, shown when something can be corrected) compares the list with what the servers run. A stack that runs on one server while the list has it on another, or none, is put on the server that runs it, after asking (`--yes` skips the question; without a terminal and without `--yes` it only lists). A stack running on several servers, a separate copy next to the placed one, or a server that didn't answer is explained and never changed. The main menu shows the first kind under the servers. Exit 0 when nothing is wrong or everything was fixed, 1 otherwise.
- **Remove a server** is also in **Set up multi-server mode** (**Multi-server — remove a server from the list**).
- **Leave multi-server mode — back to a single server** returns this machine to single-server mode. Stacks and data stay as they are; stacks placed on other servers are not moved. It offers to take this server off the other servers' lists too (it asks one of them to remove it, and that server copies the change on). If you decline, or none can be reached, they keep listing it: run `./scripts/servers.sh remove <this server> --unplace` on one of them.

### Cleaning up after leaving or removing a server

Neither option moves or deletes data, and these stay behind:

- **`POSTGRES_HOST` in `.env`** can still point at the other server. Delete the line, then install the stacks that use PostgreSQL again.
- **UFW rules** added for another server: list them with `sudo ufw status numbered` (their comment starts `ai-engineering-lab: from`) and remove them with `sudo ufw delete <number>`.
- **SSH keys:** delete the other server's line from `~/.ssh/authorized_keys`.

## Cross-Server Communication

Apps on one server reach services on another through **LAN IP and published ports**. The setup wizard sets `POSTGRES_HOST` in your `.env` automatically, and the Dashboard is configured with the right server for each stack when you install them.

> **Important:** `host.containers.internal` only resolves to the **same host**. For cross-server connections, use the remote server's LAN IP or the environment variables from `.env`.

### Example: your app → PostgreSQL (different server)

An app container of your own that reads the lab's `.env` (in its compose service: `env_file: /home/<user>/.config/containers/systemd/.env`) gets `POSTGRES_HOST` and can build its connection string from it, falling back to `host.containers.internal` on a single server:

```text
postgresql://postgres:password@${POSTGRES_HOST}:5432/mydb
```

## Firewall Rules

After saving the layout, **Set up multi-server mode** lists the ports one server needs on another, offers to add this server's UFW rules and prints the commands for the others. Each rule allows only the calling server's address:

| Caller | Needs on the other server |
|--------|---------------------------|
| LLM gateway | PostgreSQL 5432 |
| JupyterLab | LiteLLM 4000, PostgreSQL 5432 |

```bash
sudo ufw allow from 10.0.0.1 to any port 5432 proto tcp comment 'ai-engineering-lab: from alpha'
```

- The services must listen on an address the other server can reach: see **Network access** (`./scripts/network-access.sh`). One that publishes on `127.0.0.1` can't be reached from elsewhere.
- UFW doesn't filter Docker's published ports, and a cloud provider's firewall is configured separately.
- Between cloud servers, use their private network or a VPN such as Tailscale. Don't open these ports to the internet.

To reach the web pages from your own computer, see [LAN-ACCESS.md](LAN-ACCESS.md) and [REMOTE-ACCESS.md](REMOTE-ACCESS.md).

## Verification

### From one server — check connectivity to another

```bash
# Replace your-server-ip with the remote server's actual IP

# PostgreSQL
pg_isready -h your-server-ip -p 5432
# or
nc -zv your-server-ip 5432

# LiteLLM
curl http://your-server-ip:4000/health/liveliness
```

### From your Mac — check any server

```bash
curl http://your-server-ip:5050    # pgAdmin
curl http://your-server-ip:8090    # Dashboard
```

## Service Reference

| Service | Port | Protocol |
|---------|------|----------|
| PostgreSQL | 5432 | TCP |
| pgAdmin | 5050 | HTTP |
| Dashboard | 8090 | HTTP |
| Garage S3 | 3900 | HTTP |
| LiteLLM | 4000 | HTTP |
| JupyterLab | 8888 | HTTP |

## Related Docs

- [LAN-ACCESS.md](LAN-ACCESS.md) — accessing services from your Mac
- [CONTAINER-NETWORKING.md](CONTAINER-NETWORKING.md) — intra-host and cross-host networking details
- [REMOTE-ACCESS.md](REMOTE-ACCESS.md) — SSH tunnels and VPN for remote access
