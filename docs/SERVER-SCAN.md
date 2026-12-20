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
| Lab | `runtime`, `runtime_version`, `stacks_installed` | the recorded runtime (Docker) |

A value that can't be read is `unknown` or empty. When the runtime can't be queried without sudo, `stacks_installed` and `ram_lab_mb` are `unknown`.

## Limits

- `provider` is `aws`, `gcp`, `azure`, `digitalocean`, `hetzner`, `akamai`, `hostinger`, `bare-metal`, `unknown-vm` or `unknown`. It comes from the hardware strings the provider sets. Some providers, often Linode and Hostinger, look like a plain virtual machine and show as `unknown-vm`, as does a VM on your own hardware.
- No public address on an interface does **not** mean the server is private. AWS, GCP and Azure instances see only a private address and are reached through NAT.

## Out of date

The header says the scan is out of date when it is 30 days old or more, or when the CPU architecture, CPU count, RAM (by more than 5%) or presence of an NVIDIA card has changed. The menu never scans on its own.

## Exposure

The profile also decides where ports answer before a server's first install: a public IPv4 address, any virtual machine, or no private address counts as exposed. A physical server with a private address doesn't, even with a global IPv6 address from its router. See [Security Notes](SECURITY-NOTES.md).

## Recommendations

The scan and the catalog together decide how each stack is labelled in the install menus (Fits, Over capacity, Not supported here); nothing is pre-selected. The same profile always gives the same answer. The numbers are in `scripts/lib-recommend.sh`, and the per-stack requirements are estimates, not measurements.

**RAM budget**

1. OS reserve: 10% of total RAM, at least 768 MB and at most 2048 MB.
2. Other workloads: used memory minus the lab's containers and the reserve, never below zero.
3. Budget: 85% of what is left. Installed stacks count against it first.

10 GB of disk is kept free.

**Per stack**

| Verdict | Meaning |
|---|---|
| Fits | Fits in what is left, with what it depends on |
| Over capacity | Over the RAM, CPU or disk left, or something it depends on is. Says which, and when swap would help |
| Not supported here | Unsupported OS or CPU architecture, or a required GPU is missing or has too little memory. The reason names what the server has ("this server has none", "this server's GPU has 6 GB") |

Nothing is recommended or pre-selected: each stack is judged on its own against what the installed ones leave. The LLM gateway's default model is a small one (`qwen3:1.7b`) when the budget can't hold the database and the model together.

**Several servers:** stacks the server list places elsewhere satisfy dependencies and use no RAM here.

**Requirements**

| Stack | Minimum RAM MB | Typical RAM MB | Minimum CPUs | Disk GB |
|---|---|---|---|---|
| PostgreSQL | 512 | 3000 | 1 | 3 |
| Object storage | 128 | 500 | 1 | 2 |
| LLM gateway | 3072 | 5000 | 2 | 10 |
| JupyterLab | 1024 | 3000 | 1 | 8 |
| Dashboard | 32 | 100 | 1 | 1 |
| Monitoring | 768 | 2000 | 2 | 5 |
| Monitoring agent | 256 | 500 | 1 | 2 |
| Langfuse | 3072 | 6000 | 2 | 10 |
| Pipelines | 2048 | 3500 | 2 | 8 |
| Metabase | 1024 | 1500 | 1 | 3 |
| n8n | 512 | 750 | 1 | 3 |
| Open WebUI | 512 | 1000 | 1 | 5 |
| Qdrant | 512 | 1500 | 1 | 5 |
| MongoDB | 512 | 1000 | 1 | 5 |
| Streaming | 3072 | 4000 | 2 | 10 |
| MLflow | 512 | 1000 | 1 | 5 |
| Forgejo | 1024 | 2000 | 2 | 10 |
| Lakehouse | 12288 | 16000 | 4 | 20 |
| vLLM | 8000 | 8000 | 4 | 30 |
| ZenML | 512 | 1000 | 1 | 3 |

All images have amd64 and arm64 builds except ZenML's, which is amd64 only, so ZenML is not supported here on arm64. Only vLLM requires a GPU: an NVIDIA one with 8 GB of VRAM. When the scan found less (`gpu_vram_mb`), it is not supported here; when it couldn't tell, it isn't held back. MongoDB needs AVX on x86_64 and ARMv8.2 on ARM; the scan doesn't record CPU flags, so only its installer checks. The requirements per stack are in `scripts/lib-recommend.sh`.
