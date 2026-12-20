# Requirements

- **Host:** a machine at home or a VPS from any cloud provider. To set up and secure a fresh Ubuntu install first, see [ubuntu-server-configuration](https://github.com/orue/ubuntu-server-configuration).
- **OS:** Ubuntu Server 24.04 LTS or newer (the scripts use `apt`, systemd and bash 5; other distros and macOS are not supported)
- **Container runtime:** Docker Engine with the compose plugin, rootful or rootless. `./scripts/setup-docker.sh` installs it.
- **systemd user lingering** for rootless Docker, so the daemon and its containers start at boot (the setup scripts turn it on)
- **Memory:** about 3 GB at the very least; see [what each size gets](#supported-environments)
- **Access:** a user account with `sudo` (for installing packages and the firewall), and `git`
- **Optional:** [gum](https://github.com/charmbracelet/gum) for arrow-key menus and spinners. `./ai-engineering-lab.sh` installs it the first time it starts without it (Charm's apt repository, needs sudo) and restarts the menu to use it; if that fails or you cancel, the plain menus are used and it isn't tried again. Install it later with `./scripts/install-gum.sh`. Everything works without it.

### Supported environments

A home server, a single cloud VPS or several servers, on x86_64 or arm64, with or without an NVIDIA GPU. What matters is Ubuntu 24.04 or newer with systemd. All images are published for both architectures.

**Memory.** Each stack has a RAM estimate in the catalog (estimates, not measurements). The install menu keeps room for the operating system and for peaks, and compares each stack with what is left: **Fits on this server** or **Over capacity**. Add up the stacks you plan to run and check the total against the budget the scan reports.

**Scan and capacity.** **Scan this server** reads the machine without root ([docs/SERVER-SCAN.md](SERVER-SCAN.md)), and the install menus then group stacks as **Fits on this server**, **Over capacity** (asks first) and **Not supported here**.

**Security defaults.** A server that may face the internet publishes ports on `127.0.0.1` only until you choose otherwise; see [Security Notes](SECURITY-NOTES.md).

**Cloud providers.** The scan recognizes AWS, Google Cloud, Azure, DigitalOcean, Hetzner, Akamai/Linode and Hostinger from the machine's own hardware strings, without network calls. Some, often Linode and Hostinger, look like a plain virtual machine and are reported as unknown, which changes nothing: every virtual machine counts as possibly exposed. On any provider, its own firewall (security groups and the like) is separate from UFW, and many instances show only a private address while being reachable through NAT.

