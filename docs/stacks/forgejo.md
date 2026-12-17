# Forgejo

<!-- cspell:words forgejo bookworm -->

A Git server you run yourself: repositories, issues, pull requests and a container registry, with **Actions**, a CI system that reads GitHub-style workflow files.

**Not verified on a real server.** This page follows the installer and definitions, not a real run.

| | |
|---|---|
| Tier / phase | optional / 6-mlops |
| You learn | Git hosting, CI/CD |
| RAM | about 2 GB with the runner |
| Depends on | PostgreSQL |
| Cloud equivalent | GitHub + Actions |

Two containers: `ailab-forgejo`, the server, and `ailab-forgejo-runner`, which runs Actions jobs. **There is no runner under rootful Docker** (see [The runner](#the-runner)).

## Install

PostgreSQL first. Then **Install a stack → Forgejo + runner**, or:

```bash
./scripts/install-forgejo.sh
```

It creates a `forgejo` database and role in PostgreSQL, adds `FORGEJO_DB_PASSWORD`, `FORGEJO_URL`, `FORGEJO_ADMIN_USER`, `FORGEJO_ADMIN_PASSWORD` and `FORGEJO_RUNNER_SECRET` to `.env`, starts Forgejo, makes the admin account and registers the runner.

## Check it

```bash
./scripts/health.sh
```

`ailab-forgejo` should be running and healthy. Then open `FORGEJO_URL` and log in. The runner isn't in that list: look for `ailab-runner` as **Idle** under **Site administration → Actions → Runners**.

## Connect

- Web: `FORGEJO_URL` in `.env`, by default the server's address on port 3003. Clone URLs and links use it, so it must be the address you reach the server on. Change it in `.env` and run the installer again.
- Login: `FORGEJO_ADMIN_USER` (default `ailab`) and `FORGEJO_ADMIN_PASSWORD` from `.env`. The password is set when the account is made: change it in Forgejo afterwards, not in `.env`.
- Sign-up is off. Add people as the admin: **Site administration → User accounts → Create user account**.
- Git over SSH: port 2222. Add your public key under **Settings → SSH / GPG keys**, then clone with `ssh://git@<server>:2222/<owner>/<repo>.git`.

## How it fits

- Ports 3003 (web and HTTP Git) and 2222 (SSH). Joins `ailab-net` to reach PostgreSQL.
- Volume `ailab-forgejo-data` (`/var/lib/gitea`): the Git repositories, `app.ini`, attachments and packages.
- Users, issues, pull requests and settings are in the `forgejo` database in PostgreSQL.
- Images: Forgejo 17.0.3, the rootless variant (runs as uid 1000, with Forgejo's own SSH server); Forgejo runner 13.3.0.
- The runner stops and restarts with Forgejo. It has no port and no volume; its cache goes when the container is recreated.
- Settings are written from `.env` into `forgejo.env` on each install and update, and Forgejo copies them into `app.ini` when it starts. Edit `.env`, not those files. Secrets Forgejo makes itself (`SECRET_KEY`, `INTERNAL_TOKEN`) stay in `app.ini` in the volume.

## The runner

Jobs run in containers the runner starts, one per job, from `data.forgejo.org/oci/node:22-bookworm` (labels `docker` and `ubuntu-latest`). Add a workflow to a repository:

```yaml
# .forgejo/workflows/ci.yaml
on: [push]
jobs:
  test:
    runs-on: docker
    steps:
      - uses: actions/checkout@v4
      - run: echo "it runs"
```

To start job containers, the runner uses the engine's socket of the user who runs the lab. Only the runner gets it. Jobs get no socket, no privileged mode and no host folders or volumes, so `docker build` inside a job doesn't work. They join the `ailab-forgejo` network, which reaches Forgejo and nothing else of the lab. A job that broke out of its container would have the lab user's rights: every lab container, `.env` and the volumes, but not root.

**Rootful Docker gets no runner.** There, the socket belongs to root's daemon, and a runner would give CI jobs root on the server. The Git server works the same; for Actions, use Podman or rootless Docker:

- switch to Podman: `./scripts/switch-runtime.sh`
- or rootless Docker: remove Docker (menu → Container runtime → Remove runtime), then `./scripts/setup-docker.sh --mode rootless`, and install the stacks again

Jobs clone from `FORGEJO_URL`, so it has to be an address containers on the server can reach: not `localhost`.

The runner's settings are in `forgejo-runner.yaml`, written from `.env` like `forgejo.env`. It connects with `FORGEJO_RUNNER_SECRET`; the installer registers it through Forgejo's CLI, and running it again is safe.

## Back up and remove

The backup has the `ailab-forgejo-data` volume and the `forgejo` database (in the PostgreSQL dump). You need both to restore Forgejo: repositories without the database lose their issues and users, and the database without the volume points at missing repositories. Untested for restore.

Delete everything removes the volume, but not the `forgejo` database in PostgreSQL. No script drops databases, so drop it by hand if you want it gone.

## When it breaks

| Problem | Fix |
|---|---|
| "Forgejo isn't healthy" | Check `docker logs ailab-forgejo` or `journalctl --user -u ailab-forgejo.service`. A database error means PostgreSQL isn't reachable or the password changed |
| Clone URLs show `localhost` or the wrong address | Set `FORGEJO_URL` and run the installer again |
| Lost the admin password | `podman exec -it ailab-forgejo forgejo admin user change-password -u ailab -p <new>` (`docker exec` under Docker) |
| SSH clone refused | Use port 2222, user `git`, and check the key is added in your settings |
| Jobs stay "Waiting" | No runner: rootful Docker, or it isn't running. Check `podman ps` / `docker ps` for `ailab-forgejo-runner`, and its logs |
| Checkout fails to connect | `FORGEJO_URL` isn't reachable from containers. Use the server's LAN address and run the installer again |
| Runner log says it can't connect | Run the installer again: it registers the runner again |

## For production

Plain HTTP, so passwords and code cross the network unencrypted; keep it on a trusted LAN or behind a tunnel. Actions jobs run code from the repositories on this server, with the lab user's rights if one escapes its container: only give accounts to people you trust. Job containers aren't limited beyond 2 GB of memory each, one at a time. See [Known limits](../guides/production-limits.md).
