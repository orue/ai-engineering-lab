# Security Policy

## Supported versions

Only the latest version on the `main` branch is supported. Fixes are not backported; update with `git pull` and **Update containers → Update All** (see [Updating](docs/OPERATIONS-REFERENCE.md#updating)).

## Reporting a vulnerability

Please don't report security problems in a public issue or pull request. Use [private vulnerability reporting](https://github.com/orue/ai-engineering-lab/security/advisories/new) on this repository instead.

Include:

- what the problem is and what an attacker could do with it,
- the steps to reproduce it, and the script or menu option involved,
- the runtime (Podman, Docker rootful or Docker rootless), the Ubuntu version and the project version (`./ai-engineering-lab.sh --version`).

This is a personal project maintained in spare time, so there is no guaranteed response time. Reports are taken seriously, and a fix is announced in [CHANGELOG.md](CHANGELOG.md) once it's on `main`.

## Scope

In scope: problems in this project's scripts and definitions, for example

- secrets from `.env` written to logs, the terminal, world-readable files or container images,
- files or folders created with permissions that are too open,
- ports, firewall rules or `sudo` use beyond what the documentation describes,
- values from `.env`, `.ai-engineering-lab.conf` or the server list ending up executed as commands,
- unsafe temporary files, or data deleted outside what a command says it removes.

Out of scope:

- vulnerabilities in the container images (PostgreSQL, CloudBeaver, Caddy, Prometheus, Grafana and the rest), Podman, Docker or Ubuntu; report those upstream, then update with **Upgrade images to the latest versions** or the runtime and Ubuntu update options,
- problems caused by keeping the `changeme_*` default passwords or opening ports to the internet against the advice in the README.

## How the lab is meant to be secured

[Security Notes](docs/SECURITY-NOTES.md) in the README describes the security model: rootless Podman by default, what uses `sudo`, where secrets are stored, which ports are published, and why rootful Docker's published ports aren't filtered by UFW.
