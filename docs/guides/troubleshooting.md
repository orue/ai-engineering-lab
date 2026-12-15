# Troubleshooting

**For:** everyone.

Start with the menu: the header's **Checks** section names most problems with a fix, **Health check** shows each service, and **View service logs** shows why one stopped.

Entries marked **seen** happened on a real server. The others come from installer messages and the docs, and have not been reproduced.

## Collect this first

Podman:

```bash
systemctl --user status <service>
```

```bash
journalctl --user -xeu <service>
```

Docker:

```bash
docker logs <container>
```

Service and container names are in each [stack guide](../README.md#stack-guides). Do not paste `.env` values into an issue.

## Install problems

| Symptom | Cause | Fix |
|---|---|---|
| **seen:** `network ailab-net declared as external, but could not be found` on a fresh Docker server | The shared network was not created before `compose create`. Fixed in commit 9ef6649 | `git pull`, then run the installer again |
| **seen:** the Garage installer waits and times out; Garage is "unhealthy" | The Garage image has no shell, so a shell health check could never run. Fixed in commit 53d2b20 | `git pull`, then run `./scripts/install-object-storage.sh` again |
| "PostgreSQL isn't running" (LLM gateway, Langfuse, Pipelines) | They need it first | Install and start PostgreSQL, then run the installer again |
| Object storage "isn't set up (no S3 keys in .env)" | Langfuse and JupyterLab need it | Install Object storage first |
| Image build fails (JupyterLab, Pipelines) | Download or disk problem | Free space, check the network, run the installer again |
| `Couldn't pull <model>` | No network, or full disk | Fix that, run `./scripts/install-llm.sh` |
| The installers stop because of an old deployment | An install from before the `ailab-` names | `./scripts/reset.sh --leftovers` (it offers a backup first). Data is not copied to the new volumes |
| "Port already in use" | Another program, or the other runtime | `sudo ss -tlnp 'sport = :<port>'`, and `./scripts/runtime-status.sh` |
| `permission denied … docker.sock` (rootful Docker) | Your session does not have the `docker` group yet | Log out and in, or use `sudo docker` |
| Podman containers have no network after Docker ran | Docker left firewall rules behind | Make sure Docker is stopped, then reboot. Do not flush iptables by hand. See [Container runtime](../CONTAINER-RUNTIME.md#troubleshooting) |

## Reaching services

| Symptom | Cause | Fix |
|---|---|---|
| **seen:** `ERR_ADDRESS_UNREACHABLE` in Chrome on a Mac, while `curl` in Terminal works | macOS blocks local network access for apps | System Settings → Privacy & Security → Local Network: allow Chrome and your GUI clients |
| Page works on the server, not from your computer | Publish address is `127.0.0.1`, a firewall, or a different network | [Accessing the lab](accessing-the-lab.md) |
| `ufw deny` does not block a port | Rootful Docker bypasses UFW | Use the publish address or the provider's firewall |
| S3 client errors (`SignatureDoesNotMatch`, DNS for `bucket.host`) | Wrong region or addressing | Region `garage`, path-style |
| Garage admin API unreachable from your computer | It listens on `127.0.0.1` only | SSH tunnel on port 3903 |
| Langfuse or Airflow login loops, or redirects to `localhost` | `LANGFUSE_URL` or `PIPELINES_URL` is `localhost` | Set it to the server's address, run that installer again |
| JupyterLab asks for a token | By design | `JUPYTER_TOKEN` in `.env` |
| CloudBeaver asks for a password | It does not store it | `POSTGRES_PASSWORD` |

## Runtime and services

| Symptom | Cause | Fix |
|---|---|---|
| Menu says states are "unknown" | The runtime cannot be queried (daemon stopped, no user systemd session) | Read the reason shown; **Check / repair runtime** |
| Services do not start after a reboot (Podman, rootless) | Lingering is off | `loginctl show-user $USER \| grep Linger` should say `yes`; **Check / repair runtime** |
| Runtime not responding | Socket or daemon is down | `systemctl --user enable --now podman.socket`, or `sudo systemctl status docker` |
| `grep $USER /etc/subuid` shows nothing | No subordinate IDs for rootless | **Check / repair runtime** |
| Both runtimes are running containers | A switch did not finish, or you started the other by hand | `./scripts/runtime-status.sh`, then **Switch active runtime** or **Roll back unfinished switch** |
| Quadlet will not load (Podman) | Syntax error | `/usr/libexec/podman/quadlet --dryrun --user` |

## Data and passwords

| Symptom | Cause | Fix |
|---|---|---|
| Changed `POSTGRES_PASSWORD` in `.env`, logins still use the old one | PostgreSQL sets it when the data volume is first created | `ALTER ROLE …` in the database, then update `.env` |
| `.env` is missing new variables after `git pull` | `.env` is not updated for you | Compare with `.env.example` ([Updating](../../README.md#updating)) |
| A config change on the server vanished | Update copies config files from the repo | Make the change in the repo |
| Logs fill the disk | Journal growth | [Log management](../LOG-MANAGEMENT.md) |

## Monitoring

| Symptom | Cause | Fix |
|---|---|---|
| Dashboards are empty | No agent, or it cannot reach Prometheus | Install the agent; check Prometheus **Status → Targets** |
| Logs have no container names | Journal fields differ | `./tests/probe-journal.sh` |
| New server missing in Grafana | Prometheus does not list it | `./scripts/install-monitoring.sh` again |

## Still stuck

Open an issue with: the runtime and mode, Ubuntu version, CPU architecture, RAM, which stack, what you ran, and the log output above.
