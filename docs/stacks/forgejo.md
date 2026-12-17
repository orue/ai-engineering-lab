# Forgejo

<!-- cspell:words forgejo -->

A Git server you run yourself: repositories, issues, pull requests and a container registry, with **Actions**, a CI system that reads GitHub-style workflow files.

**Not verified on a real server.** This page follows the installer and definitions, not a real run.

| | |
|---|---|
| Tier / phase | optional / 6-mlops |
| You learn | Git hosting, CI/CD |
| RAM | about 2 GB with the runner |
| Depends on | PostgreSQL |
| Cloud equivalent | GitHub + Actions |

One container for now, `ailab-forgejo`. The runner that executes Actions jobs, `ailab-forgejo-runner`, comes in a later change.

## Install

PostgreSQL first. Then **Install a stack → Forgejo + runner**, or:

```bash
./scripts/install-forgejo.sh
```

It creates a `forgejo` database and role in PostgreSQL, adds `FORGEJO_DB_PASSWORD`, `FORGEJO_URL`, `FORGEJO_ADMIN_USER` and `FORGEJO_ADMIN_PASSWORD` to `.env`, starts Forgejo and makes the admin account.

## Check it

```bash
./scripts/health.sh
```

`ailab-forgejo` should be running and healthy. Then open `FORGEJO_URL` and log in.

## Connect

- Web: `FORGEJO_URL` in `.env`, by default the server's address on port 3003. Clone URLs and links use it, so it must be the address you reach the server on. Change it in `.env` and run the installer again.
- Login: `FORGEJO_ADMIN_USER` (default `ailab`) and `FORGEJO_ADMIN_PASSWORD` from `.env`. The password is set when the account is made: change it in Forgejo afterwards, not in `.env`.
- Sign-up is off. Add people as the admin: **Site administration → User accounts → Create user account**.
- Git over SSH: port 2222. Add your public key under **Settings → SSH / GPG keys**, then clone with `ssh://git@<server>:2222/<owner>/<repo>.git`.

## How it fits

- Ports 3003 (web and HTTP Git) and 2222 (SSH). Joins `ailab-net` to reach PostgreSQL.
- Volume `ailab-forgejo-data` (`/var/lib/gitea`): the Git repositories, `app.ini`, attachments and packages.
- Users, issues, pull requests and settings are in the `forgejo` database in PostgreSQL.
- Image: Forgejo 17.0.3, the rootless variant (runs as uid 1000, with Forgejo's own SSH server).
- Settings are written from `.env` into `forgejo.env` on each install and update, and Forgejo copies them into `app.ini` when it starts. Edit `.env`, not those files. Secrets Forgejo makes itself (`SECRET_KEY`, `INTERNAL_TOKEN`) stay in `app.ini` in the volume.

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

## For production

Plain HTTP, so passwords and code cross the network unencrypted; keep it on a trusted LAN or behind a tunnel. Actions jobs run code from the repositories on this server: only give accounts to people you trust. See [Known limits](../guides/production-limits.md).
