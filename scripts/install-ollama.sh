#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "ollama"

echo "=== Ollama LLM Installer ==="
echo

# Check prerequisites
if ! command -v podman &>/dev/null; then
    echo "Error: podman is not installed. See docs/INSTALL-PODMAN.md"
    exit 1
fi

if ! loginctl show-user "$USER" 2>/dev/null | grep -q "Linger=yes"; then
    echo "Error: User lingering is not enabled."
    echo "Run: sudo loginctl enable-linger $USER"
    exit 1
fi

# Detect GPU
USE_GPU=false
echo "Checking for NVIDIA GPU..."
if command -v nvidia-smi &>/dev/null; then
    echo "NVIDIA GPU detected:"
    nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null || true
    echo
    read -rp "Use GPU acceleration? (Y/n) " answer
    if [[ ! "$answer" =~ ^[Nn] ]]; then
        USE_GPU=true
        # Check for CDI support
        if [ ! -d "/etc/cdi" ] && [ ! -d "/var/run/cdi" ]; then
            echo "Warning: CDI (Container Device Interface) may not be configured."
            echo "For GPU passthrough, install nvidia-container-toolkit and run:"
            echo "  sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml"
            echo
            read -rp "Continue anyway? (y/N) " answer
            if [[ ! "$answer" =~ ^[Yy] ]]; then
                exit 1
            fi
        fi
    fi
else
    echo "No NVIDIA GPU detected. Installing CPU-only version."
fi

# Create quadlet directory
mkdir -p "$QUADLET_DIR"

# Copy quadlet files
echo "Copying quadlet files..."
cp "$PROJECT_DIR/quadlets/ollama/ollama.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/ollama/ollama.volume" "$QUADLET_DIR/"

if [ "$USE_GPU" = true ]; then
    echo "Using GPU-accelerated configuration..."
    cp "$PROJECT_DIR/quadlets/ollama/ollama-gpu.container" "$QUADLET_DIR/ollama.container"
else
    echo "Using CPU-only configuration..."
    cp "$PROJECT_DIR/quadlets/ollama/ollama.container" "$QUADLET_DIR/"
fi

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services
echo "Starting Ollama..."
systemctl --user start ollama.service

# Enable on boot
systemctl --user enable ollama.service

echo
echo "=== Ollama installed ==="
echo "  API: http://localhost:11434"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
if [ "$USE_GPU" = true ]; then
    echo "  Mode: GPU-accelerated"
else
    echo "  Mode: CPU-only"
fi
echo
echo "Pull a model:"
echo "  podman exec ollama ollama pull llama3.2"
echo
echo "Check status:"
echo "  systemctl --user status ollama.service"
