#!/usr/bin/env bash
# install-monitoring-agent.sh — Install the agent that sends this server's metrics and logs to the monitoring stack.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "monitoring-agent"

ui_header "Monitoring Agent Installer"

check_install_prereqs monitoring-agent
load_config 2>/dev/null || true

# Where logs go: Loki, wherever monitoring runs (by container name when it is
# on this server, by address when it is on another).
if [ -z "${STACK_SERVER[monitoring]:-}" ] && [ "${DEPLOYMENT_MODE:-single}" = multi ]; then
    ui_error "Monitoring isn't placed on any server yet (./scripts/setup-servers.sh), so there is nowhere to send logs."
    exit 1
fi
loki=$(lab_endpoint monitoring ailab-loki 3100 3100)
this="${THIS_SERVER:-$(hostname -s 2>/dev/null || echo local)}"
textfile="$AI_ENGINEERING_LAB_AGENT_DIR/textfile"
mkdir -p "$textfile"
chmod 755 "$AI_ENGINEERING_LAB_AGENT_DIR" "$textfile"

# Derived settings, rewritten on every run.
_write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" LOKI_URL "LOKI_URL=http://$loki/loki/api/v1/push"
_write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" AILAB_SERVER_NAME "AILAB_SERVER_NAME=$this"
_write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" AILAB_AGENT_TEXTFILE_DIR "AILAB_AGENT_TEXTFILE_DIR=$textfile"

# Alloy reads this server's journal files (no runtime socket is mounted into
# any container): the lab's containers log to the journal.
journal_dirs=()
for d in /var/log/journal /run/log/journal; do
    [ -d "$d" ] && journal_dirs+=("$d")
done
if [ ${#journal_dirs[@]} -eq 0 ]; then
    ui_warning "No systemd journal directory found: logs can't be shipped from this server."
fi
groups=" $(id -nG) "
if ! is_docker && [[ "$groups" != *" systemd-journal "* && "$groups" != *" adm "* ]]; then
    ui_warning "$USER isn't in the systemd-journal group, so Alloy may not read the journal."
    echo "  Fix: sudo usermod -aG systemd-journal $USER  (log out and in again), then re-run this."
fi

was_installed=false
is_stack_installed monitoring-agent && was_installed=true

echo "Staging stack files..."
stage_stack "monitoring-agent"
copy_stack_config_files "monitoring-agent"

if is_docker; then
    dir="$COMPOSE_DEPLOY_DIR/monitoring-agent"
    {
        echo "services:"
        echo "  ailab-alloy:"
        echo "    volumes:"
        for d in "${journal_dirs[@]}"; do echo "      - $d:$d:ro"; done
        [ ${#journal_dirs[@]} -gt 0 ] || echo "      []"
    } > "$dir/compose.journal.yaml"
    gpu_state=off
    gpu_ready && gpu_state=on
    { echo "compose.yaml"; echo "compose.journal.yaml"; [ "$gpu_state" != on ] || echo "compose.gpu.yaml"; } > "$dir/.compose-files"
else
    f="$QUADLET_DIR/ailab-alloy.container"
    for d in "${journal_dirs[@]}"; do
        grep -q "^Volume=$d:" "$f" || sed -i "/^Volume=\/etc\/machine-id/a Volume=$d:$d:ro" "$f"
    done
    gpu_state=off
    gpu_ready && gpu_state=on
    # The GPU exporter is part of the stack's files; without a usable GPU it is not deployed.
    if [ "$gpu_state" = off ]; then
        systemctl --user disable --now ailab-gpu-exporter.service &>/dev/null || true
        rm -f "$QUADLET_DIR/ailab-gpu-exporter.container"
    fi
fi
if [ "$gpu_state" = on ]; then
    echo "NVIDIA GPU found: the GPU exporter will run."
elif gpu_present; then
    ui_warning "An NVIDIA GPU is present but the container toolkit isn't set up: no GPU metrics."
    echo "  $(gpu_setup_hint)"
fi

ensure_stack_volumes "monitoring-agent"
write_agent_container_names
echo "Starting node-exporter, cAdvisor and Alloy..."
start_stack "monitoring-agent"
[ "$was_installed" = false ] || apply_stack "monitoring-agent"
if ! is_docker && [ "$gpu_state" = on ]; then
    systemctl --user daemon-reload
    service_ctl start ailab-gpu-exporter.service || true
fi

echo
ui_success "Monitoring agent installed on $this"
echo "  Metrics: node-exporter :9100, cAdvisor :9180$([ "$gpu_state" = on ] && echo ', GPU exporter :9835')"
echo "  Logs:    Alloy → $loki"
echo "  These ports have no password: keep them on a private network (docs/LAN-ACCESS.md)."
if [ "${DEPLOYMENT_MODE:-single}" = multi ]; then
    echo "  Re-run the monitoring installer where monitoring runs, so Prometheus lists this server."
fi
echo
print_status_hint "monitoring-agent"
refresh_dashboard_status
