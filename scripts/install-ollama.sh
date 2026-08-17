#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "ollama"

ui_header "Ollama LLM Installer"

# --- GPU detection (first thing the user sees) ---
USE_GPU=false
if command -v nvidia-smi &>/dev/null; then
    gpu_name=$(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null || echo "unknown")
    echo -e "  ${GREEN}●${NC} NVIDIA GPU detected: ${BOLD}${gpu_name}${NC}"

    # Check CDI status
    if [ -f "/etc/cdi/nvidia.yaml" ] || [ -f "/var/run/cdi/nvidia.yaml" ]; then
        echo -e "  ${GREEN}●${NC} CDI configured — GPU passthrough ready"
        echo
        if ui_confirm "Use GPU acceleration?" "Yes"; then
            USE_GPU=true
        fi
    elif command -v nvidia-ctk &>/dev/null; then
        echo -e "  ${YELLOW}●${NC} CDI not configured (nvidia-container-toolkit installed)"
        echo
        if ui_confirm "Use GPU acceleration?" "Yes"; then
            echo
            echo "  Generating CDI spec..."
            echo -e "  ${DIM}sudo nvidia-ctk cdi generate --output=/var/run/cdi/nvidia.yaml${NC}"
            echo
            if ui_confirm "Run this now?" "Yes"; then
                sudo mkdir -p /var/run/cdi
                sudo nvidia-ctk cdi generate --output=/var/run/cdi/nvidia.yaml
                echo -e "  ${GREEN}CDI configured.${NC}"
                USE_GPU=true
            else
                echo -e "  ${YELLOW}Skipping GPU — installing CPU-only.${NC}"
            fi
        fi
    else
        echo -e "  ${RED}●${NC} nvidia-container-toolkit not installed"
        echo
        echo "  GPU passthrough requires nvidia-container-toolkit + CDI."
        echo "  Install it with these commands:"
        echo
        echo -e "  ${DIM}# 1. Add the NVIDIA container toolkit repo"
        echo "  curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \\"
        echo "    | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg"
        echo "  curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \\"
        echo "    | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \\"
        echo "    | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list"
        echo ""
        echo "  # 2. Install the toolkit"
        echo "  sudo apt-get update && sudo apt-get install -y nvidia-container-toolkit"
        echo ""
        echo "  # 3. Generate the CDI spec"
        echo "  sudo mkdir -p /var/run/cdi"
        echo -e "  sudo nvidia-ctk cdi generate --output=/var/run/cdi/nvidia.yaml${NC}"
        echo
        echo "  See: https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html"
        echo
        if ! ui_confirm "Continue with CPU-only?" "Yes"; then
            exit 0
        fi
    fi
else
    echo -e "  ${DIM}○${NC} No NVIDIA GPU detected — CPU-only mode"
fi

if [ "$USE_GPU" = true ]; then
    echo -e "  Mode: ${GREEN}GPU-accelerated${NC}"
else
    echo -e "  Mode: ${CYAN}CPU-only${NC}"
fi
echo

# --- Prerequisites ---
if ! command -v podman &>/dev/null; then
    ui_error "podman is not installed. See docs/INSTALL-PODMAN.md"
    exit 1
fi

if ! loginctl show-user "$USER" 2>/dev/null | grep -q "Linger=yes"; then
    ui_error "User lingering is not enabled."
    echo "    Run: sudo loginctl enable-linger $USER"
    exit 1
fi

# --- Install ---
mkdir -p "$QUADLET_DIR"

echo "Copying quadlet files..."
cp "$PROJECT_DIR/quadlets/ollama/ollama.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/ollama/ollama.volume" "$QUADLET_DIR/"

# Remove a stray ollama-gpu.container if one exists (e.g. from manually copying the
# repo file instead of installing through this script, or a leftover from an earlier
# GPU/CPU switch). Both variants set ContainerName=ollama, so if both are present the
# second unit to start fails because the container name is already taken.
if [ -f "$QUADLET_DIR/ollama-gpu.container" ]; then
    ui_warning "Removing stray ollama-gpu.container (conflicts with ContainerName=ollama)"
    rm -f "$QUADLET_DIR/ollama-gpu.container"
    systemctl --user reset-failed ollama-gpu.service 2>/dev/null || true
fi

if [ "$USE_GPU" = true ]; then
    cp "$PROJECT_DIR/quadlets/ollama/ollama-gpu.container" "$QUADLET_DIR/ollama.container"
else
    cp "$PROJECT_DIR/quadlets/ollama/ollama.container" "$QUADLET_DIR/"
fi

echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services (quadlet units are auto-enabled on boot)
echo "Starting Ollama..."
systemctl --user start ollama.service

echo
ui_success "Ollama installed"
echo "  API: http://localhost:11434"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
if [ "$USE_GPU" = true ]; then
    echo -e "  Mode: ${GREEN}GPU-accelerated${NC}"
else
    echo -e "  Mode: ${CYAN}CPU-only${NC}"
fi
echo
echo "Pull a model:"
echo "  podman exec ollama ollama pull llama3.2"
echo
echo "Check status:"
echo "  systemctl --user status ollama.service"
