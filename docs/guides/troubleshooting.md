# Troubleshooting

For anyone with something broken. Start with the menu. The header's **Checks** section names most problems with a fix, **Health check** shows each service, and **View service logs** shows why one stopped.

Rows marked **seen** happened on a real server. The rest come from installer messages and the docs and haven't been reproduced.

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

Service and container names are in each [stack guide](../README.md#stack-guides). Don't paste `.env` values into an issue.

## Install

| Problem | Cause and fix |
|---|---|
| **Seen.** `network ailab-net declared as external, but could not be found`, fresh Docker server | The shared network wasn't created before `compose create`. Fixed in 9ef6649. `git pull`, install again |
| **Seen.** Garage installer times out, Garage "unhealthy" | The image has no shell, so the old health check could never run. Fixed in 53d2b20. `git pull`, run `./scripts/install-object-storage.sh` again |
| "PostgreSQL isn't running" (LLM gateway, Langfuse, Pipelines) | Install and start PostgreSQL first |
| "Object storage isn't set up" | Install it first (Langfuse and JupyterLab need it) |
| Image build fails (JupyterLab, Pipelines) | Free disk space, check the network, run the installer again |
| `Couldn't pull <model>` | Check network and disk, run `./scripts/install-llm.sh` |
| Installers stop on an old deployment | It's from before the `ailab-` names. Run `./scripts/reset.sh --leftovers` (offers a backup). Data isn't copied to the new volumes |
| Port already in use | `sudo ss -tlnp 'sport = :<port>'`, and `./scripts/runtime-status.sh` in case it's the other runtime |
| `permission denied … docker.sock` (rootful Docker) | Your session doesn't have the `docker` group yet. Log out and in, or use `sudo docker` |
| Podman containers have no network after Docker ran | Docker left firewall rules behind. Make sure it's stopped, then reboot. Don't flush iptables by hand ([details](../CONTAINER-RUNTIME.md#troubleshooting)) |

## Reaching services

| Problem | Cause and fix |
|---|---|
| **Seen.** `ERR_ADDRESS_UNREACHABLE` in Chrome on a Mac, `curl` works | macOS Local Network permission. System Settings → Privacy & Security → Local Network |
| Works on the server, not from your computer | Publish address, firewall or network: [Accessing the lab](accessing-the-lab.md) |
| `ufw deny` doesn't block a port | Rootful Docker bypasses UFW. Use the publish address or your provider's firewall |
| S3 errors (`SignatureDoesNotMatch`, DNS for `bucket.host`) | Use region `garage` and path-style |
| Garage admin API unreachable | It listens on `127.0.0.1` only. Use a tunnel |
| Langfuse or Airflow login loops or goes to `localhost` | Set `LANGFUSE_URL` or `PIPELINES_URL` to the server's address, run that installer again |

## Runtime and services

| Problem | Cause and fix |
|---|---|
| Menu says states are "unknown" | The runtime can't be queried. Read the reason shown, then **Check / repair runtime** |
| Services don't start after a reboot (rootless) | Lingering is off. `loginctl show-user $USER \| grep Linger` should say `yes` |
| Runtime not responding | `systemctl --user enable --now podman.socket`, or `sudo systemctl status docker` |
| Both runtimes run containers | A switch didn't finish, or you started the other by hand. `./scripts/runtime-status.sh`, then **Switch active runtime** or **Roll back unfinished switch** |
| Podman won't load a quadlet | `/usr/libexec/podman/quadlet --dryrun --user` shows the syntax error |

## Data and settings

| Problem | Cause and fix |
|---|---|
| Changed `POSTGRES_PASSWORD`, logins still use the old one | PostgreSQL sets it when the volume is created. Use `ALTER ROLE`, then update `.env` |
| New variables missing from `.env` after `git pull` | Your `.env` isn't updated for you. Compare it with `.env.example` ([details](../OPERATIONS-REFERENCE.md#updating)) |
| A config change on the server disappeared | Update copies config files from the repo. Change the repo |
| Logs fill the disk | [Log management](../LOG-MANAGEMENT.md) |

## Monitoring

| Problem | Cause and fix |
|---|---|
| Dashboards are empty | No agent, or it can't reach Prometheus. Check **Status → Targets** |
| Logs have no container names | Run `./tests/probe-journal.sh` |
| A new server is missing in Grafana | Run `./scripts/install-monitoring.sh` again |

## Still stuck

Open an issue with your runtime and mode, Ubuntu version, CPU architecture, RAM, the stack, what you ran, and the log output above.
