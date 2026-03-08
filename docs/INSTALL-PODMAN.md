# Installing Podman on Ubuntu 24.04 LTS

This guide installs Podman 4.9+ with rootless support and Quadlet integration.

## Quick Setup

Run the automated setup script:

```bash
./scripts/setup-podman.sh
```

This handles everything below — install, rootless config, lingering, socket, and Quadlet verification. The rest of this page documents the manual steps for reference.

## 1. Install Podman

```bash
sudo apt update
sudo apt install -y podman
```

Verify the version:
```bash
podman --version
# podman version 4.9.x
```

## 2. Enable Rootless Mode

### Subuid/Subgid Mappings

Ensure your user has subordinate UID/GID ranges:
```bash
grep $USER /etc/subuid /etc/subgid
```

If missing, add them:
```bash
sudo usermod --add-subuids 100000-165535 --add-subgids 100000-165535 $USER
```

### Enable Lingering

Lingering keeps your user's systemd instance running after logout, which is required for containers to persist:
```bash
sudo loginctl enable-linger $USER
```

Verify:
```bash
loginctl show-user $USER | grep Linger
# Linger=yes
```

## 3. Enable the Podman Socket

The Podman socket provides an API endpoint compatible with Docker tools:
```bash
systemctl --user enable --now podman.socket
```

Verify:
```bash
systemctl --user status podman.socket
curl --unix-socket $XDG_RUNTIME_DIR/podman/podman.sock http://localhost/_ping
# OK
```

## 4. Verify Quadlet Support

Quadlets are built into Podman 4.4+. Verify the generator exists:
```bash
ls /usr/libexec/podman/quadlet
```

Create the quadlet directory:
```bash
mkdir -p ~/.config/containers/systemd
```

Test the generator:
```bash
/usr/libexec/podman/quadlet --dryrun --user
```

## 5. Enable Auto-Update Timer

Podman can automatically check for newer versions of container images and restart services when updates are available. Containers must have `AutoUpdate=registry` in their Quadlet file (all homelab containers include this).

```bash
systemctl --user enable --now podman-auto-update.timer
```

Verify:
```bash
systemctl --user status podman-auto-update.timer
```

To manually trigger an update check:
```bash
podman auto-update --dry-run   # preview what would update
podman auto-update              # apply updates
```

## 6. Install Gum (Optional)

[Gum](https://github.com/charmbracelet/gum) provides enhanced terminal UI components (fuzzy-search menus, styled output, spinners, confirmations) used by the homelab scripts. All scripts work without it — gum just makes the UI nicer.

```bash
sudo mkdir -p /etc/apt/keyrings
curl -fsSL https://repo.charm.sh/apt/gpg.key | sudo gpg --dearmor -o /etc/apt/keyrings/charm.gpg
echo "deb [signed-by=/etc/apt/keyrings/charm.gpg] https://repo.charm.sh/apt/ * *" | sudo tee /etc/apt/sources.list.d/charm.list
sudo apt update && sudo apt install gum
```

Verify:
```bash
gum --version
```

## 7. Configure Container Storage (Optional)

By default, rootless Podman stores images and volumes in `~/.local/share/containers/`. To customize:

```bash
mkdir -p ~/.config/containers
cat > ~/.config/containers/storage.conf << 'EOF'
[storage]
driver = "overlay"
EOF
```

## 8. Test Your Installation

Run a quick test:
```bash
podman run --rm docker.io/library/hello-world
```

Test a rootless container with port mapping:
```bash
podman run --rm -d -p 8080:80 --name test-caddy docker.io/library/caddy:2.11.2-alpine
curl http://localhost:8080
podman stop test-caddy
```

## Next Steps

- Return to the [main README](../README.md) and run the interactive installer
- See [REMOTE-ACCESS.md](REMOTE-ACCESS.md) for connecting from your workstation
