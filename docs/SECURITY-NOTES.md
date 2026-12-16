# Security notes

**Where ports answer.** Before the first install, the lab decides from the server scan:

- A server that may face the internet (a public IPv4 address, or any virtual machine, since clouds often hide the public address behind NAT) publishes ports on `127.0.0.1` only. Reach them through an SSH tunnel (`ssh -L 8888:127.0.0.1:8888 you@server`) or switch to its Tailscale or private address. With several servers it uses the private address in the server list, so they can reach each other.
- A physical machine on a private network publishes on every interface.

Servers installed earlier keep publishing everywhere until you change it under **Network access**. A provider's firewall (AWS security groups, GCP, Azure, Hetzner, DigitalOcean) is separate from UFW, and Docker's published ports bypass UFW. If you bind to a Tailscale address, Docker containers may not come back after a reboot when Tailscale starts later; restart them from the menu.

**Passwords.** A new install replaces missing or `changeme_` passwords for PostgreSQL and pgAdmin with generated ones in `.env`. Existing data keeps its password. The dashboard has no login. It shows each server's name, address, hardware and what runs there, to anyone who can open it.

- **Install from the repo you can read.** There is no `curl | bash` installer: you clone the repository and run the scripts from it, so you can read every script before running it.
- **Rootless by default.** Podman runs every container as your user under systemd. Docker can run rootless too. Rootful Docker runs containers through a root daemon that only trusted users should control ([Docker docs](https://docs.docker.com/engine/security/#docker-daemon-attack-surface)), and membership in the `docker` group grants root-level privileges ([Docker docs](https://docs.docker.com/engine/install/linux-postinstall/)).
- **What uses `sudo`:** installing packages (the runtime, gum), the firewall, enabling lingering, and Docker's setup (its apt repository, the `docker` group, rootless prerequisites). Stacks are installed and run without it.
- **Secrets live in one file:** `~/.config/containers/systemd/.env`, outside the repo. **Edit settings (.env)** creates it readable only by you (`chmod 600`). Replace every `changeme_*` password before installing anything.
- **Published ports:** 5432 (PostgreSQL), 5050 (pgAdmin), 3900 (Garage S3; its admin port 3903 listens on 127.0.0.1 only), 4000 (LiteLLM), 8888 (JupyterLab) and 8090 (Dashboard), on the address described above. The lab has no TLS proxy: for access from outside your network use SSH tunnels or a VPN ([docs/REMOTE-ACCESS.md](REMOTE-ACCESS.md)), and open only what you need with **Firewall (UFW)**.
- **Rootful Docker bypasses UFW.** Docker writes its own firewall rules, so ports it publishes are reachable even when UFW would block them ([Docker docs](https://docs.docker.com/engine/network/packet-filtering-firewalls/#docker-and-ufw)). Podman and rootless Docker publish ports as normal user processes, which UFW does filter.
- **Found a security problem?** Report it privately, as described in [SECURITY.md](../SECURITY.md).
