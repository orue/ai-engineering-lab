#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "ollama"

echo -e "${BOLD}=== Ollama LLM Installer ===${NC}"
echo

# --- GPU detection (first thing the user sees) ---
USE_GPU=false
if command -v nvidia-smi &>/dev/null; then
    gpu_name=$(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null || echo "unknown")
    echo -e "  ${GREEN}●${NC} NVIDIA GPU detected: ${BOLD}${gpu_name}${NC}"

    # Check CDI status
    if [ -f "/etc/cdi/nvidia.yaml" ] || [ -f "/var/run/cdi/nvidia.yaml" ]; then
        echo -e "  ${GREEN}●${NC} CDI configured — GPU passthrough ready"
        echo
        read -rp "Use GPU acceleration? (Y/n) " answer
        if [[ ! "$answer" =~ ^[Nn] ]]; then
            USE_GPU=true
        fi
    elif command -v nvidia-ctk &>/dev/null; then
        echo -e "  ${YELLOW}●${NC} CDI not configured (nvidia-container-toolkit installed)"
        echo
        read -rp "Use GPU acceleration? (Y/n) " answer
        if [[ ! "$answer" =~ ^[Nn] ]]; then
            echo
            echo "  Generating CDI spec..."
            echo -e "  ${DIM}sudo nvidia-ctk cdi generate --output=/var/run/cdi/nvidia.yaml${NC}"
            echo
            read -rp "  Run this now? (Y/n) " cdi_answer
            if [[ ! "$cdi_answer" =~ ^[Nn] ]]; then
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
        read -rp "Continue with CPU-only? (Y/n) " answer
        if [[ "$answer" =~ ^[Nn] ]]; then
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
    echo -e "${RED}Error: podman is not installed.${NC} See docs/INSTALL-PODMAN.md"
    exit 1
fi

if ! loginctl show-user "$USER" 2>/dev/null | grep -q "Linger=yes"; then
    echo -e "${RED}Error: User lingering is not enabled.${NC}"
    echo "Run: sudo loginctl enable-linger $USER"
    exit 1
fi

# --- Install ---
mkdir -p "$QUADLET_DIR"

echo "Copying quadlet files..."
cp "$PROJECT_DIR/quadlets/ollama/ollama.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/ollama/ollama.volume" "$QUADLET_DIR/"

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
echo -e "${GREEN}=== Ollama installed ===${NC}"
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
