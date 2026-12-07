# Server scan

The scan records what a machine has, so the lab doesn't have to assume particular hardware. Run it from the menu (**System → Scan this server**) or directly:

```bash
./scripts/scan-server.sh
```

`--json` prints the profile as JSON and `--profile` as `key=value` lines. The scan needs no root, makes no network calls and changes nothing except the profile file, `~/.config/ai-engineering-lab/server-profile`.

## What is detected

| Area | Keys | Source |
|---|---|---|
| Profile | `format`, `scanned_at`, `scanned_epoch` | |
| CPU | `arch`, `cpus`, `cpu_model` | `uname`, `nproc`, `/proc/cpuinfo` |
| Memory (MB) | `ram_total_mb`, `ram_available_mb`, `ram_lab_mb` (used by the lab's containers), `swap_mb` | `/proc/meminfo`, runtime `stats` |
| Disk (GB free) | `disk_free_storage_gb`, `disk_free_home_gb` | `df` on the runtime's storage and `$HOME` |
| GPU | `gpu` (`nvidia`, `nvidia-no-driver`, `other`, `none`), `gpu_device`, `gpu_model`, `gpu_count`, `gpu_vram_mb`, `gpu_driver`, `gpu_toolkit` | `nvidia-smi`, `/sys/class/drm` |
| OS | `os_id`, `os_version`, `os_supported` (Ubuntu 24.04 or newer), `kernel`, `cgroup_v2`, `systemd` | `/etc/os-release`, `uname`, `/sys/fs/cgroup`, `systemctl` |
| Machine | `virt`, `provider` | `systemd-detect-virt`, `/sys/class/dmi/id` |
| Network | `public_ipv4`, `public_ipv6`, `private_ips`, `tailscale`, `tailscale_ip`, `ufw`, `ports_listening` | `ip`, `tailscale`, `/etc/ufw/ufw.conf`, `ss` |
| Lab | `runtime`, `runtime_version`, `stacks_installed` | the active runtime |

A value that can't be read is `unknown` or empty. When the runtime can't be queried without sudo, `stacks_installed` and `ram_lab_mb` are `unknown`.

## Limits

- `provider` is `aws`, `gcp`, `azure`, `digitalocean`, `hetzner`, `akamai`, `hostinger`, `bare-metal`, `unknown-vm` or `unknown`. It comes from the hardware strings the provider sets. Some providers, often Linode and Hostinger, look like a plain virtual machine and show as `unknown-vm`, as does a VM on your own hardware.
- No public address on an interface does **not** mean the server is private. AWS, GCP and Azure instances see only a private address and are reached through NAT.

## Out of date

The header says the scan is out of date when it is 30 days old or more, or when the CPU architecture, CPU count, RAM (by more than 5%) or presence of an NVIDIA card has changed. The menu never scans on its own.
