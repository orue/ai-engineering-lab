# Installing Podman on Ubuntu 24.04 LTS

This guide installs Podman 5.8+ with rootless support and Quadlet integration.

## 1. Add the Podman Repository

Ubuntu 24.04 ships Podman 4.x. For Podman 5.8+, add the upstream Kubic repository:

```bash
# Add the Kubic unstable repo for the latest Podman
sudo mkdir -p /etc/apt/keyrings
curl -fsSL "https://download.opensuse.org/repositories/devel:/kubic:/libcontainers:/unstable/xUbuntu_24.04/Release.key" \
  | gpg --dearmor \
  | sudo tee /etc/apt/keyrings/devel_kubic_libcontainers_unstable.gpg > /dev/null

echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/devel_kubic_libcontainers_unstable.gpg] \
  https://download.opensuse.org/repositories/devel:/kubic:/libcontainers:/unstable/xUbuntu_24.04/ /" \
  | sudo tee /etc/apt/sources.list.d/devel:kubic:libcontainers:unstable.list > /dev/null
```

## 2. Install Podman

```bash
sudo apt update
sudo apt install -y podman
```

Verify the version:
```bash
podman --version
# podman version 5.8.x
```

## 3. Enable Rootless Mode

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

## 4. Enable the Podman Socket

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

## 5. Verify Quadlet Support

Quadlets are built into Podman 5.x. Verify the generator exists:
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

## 6. Configure Container Storage (Optional)

By default, rootless Podman stores images and volumes in `~/.local/share/containers/`. To customize:

```bash
mkdir -p ~/.config/containers
cat > ~/.config/containers/storage.conf << 'EOF'
[storage]
driver = "overlay"
EOF
```

## 7. Test Your Installation

Run a quick test:
```bash
podman run --rm docker.io/library/hello-world
```

Test a rootless container with port mapping:
```bash
podman run --rm -d -p 8080:80 --name test-nginx docker.io/library/nginx:stable-alpine
curl http://localhost:8080
podman stop test-nginx
```

## Next Steps

- Return to the [main README](../README.md) and run the interactive installer
- See [REMOTE-ACCESS.md](REMOTE-ACCESS.md) for connecting from your workstation
