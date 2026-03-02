#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "postgresql"

echo "=== PostgreSQL + pgAdmin Installer ==="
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

# Check for environment file
if [ ! -f "$QUADLET_DIR/.env" ]; then
    echo "Warning: $QUADLET_DIR/.env not found."
    echo "Copy .env.example and configure it:"
    echo "  cp $PROJECT_DIR/.env.example $QUADLET_DIR/.env"
    echo
    read -rp "Continue without .env? (y/N) " answer
    if [[ ! "$answer" =~ ^[Yy] ]]; then
        exit 1
    fi
fi

# Create quadlet directory
mkdir -p "$QUADLET_DIR"

# Copy quadlet files
echo "Copying quadlet files..."
cp "$PROJECT_DIR/quadlets/postgresql/postgresql.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/postgresql/postgresql.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/postgresql/pgadmin.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/postgresql/postgresql.container" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/postgresql/pgadmin.container" "$QUADLET_DIR/"

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services
echo "Starting PostgreSQL..."
systemctl --user start postgresql.service

echo "Starting pgAdmin..."
systemctl --user start pgadmin.service

# Enable on boot
systemctl --user enable postgresql.service
systemctl --user enable pgadmin.service

echo
echo "=== PostgreSQL + pgAdmin installed ==="
echo "  PostgreSQL: localhost:5432"
echo "  pgAdmin:    http://localhost:5050"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "Check status:"
echo "  systemctl --user status postgresql.service"
echo "  systemctl --user status pgadmin.service"
