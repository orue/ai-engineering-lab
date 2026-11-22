#!/usr/bin/env bash
set -euo pipefail

# upgrade.sh — Upgrade a stack's images to the latest available version,
#               update all references (quadlets + lib-homelab.sh + update.sh),
#               clean the image cache, and restart services.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh"

ui_header "Homelab Containers — Upgrade to Latest"

if ! command -v "$HOMELAB_RUNTIME" &>/dev/null; then
    ui_error "$HOMELAB_RUNTIME is not installed."
    exit 1
fi

# ──────────────────────────────────────────────────────────────
# Image helpers
# ──────────────────────────────────────────────────────────────

# Strip tag: "docker.io/ollama/ollama:0.17.7" → "docker.io/ollama/ollama"
image_base() { echo "${1%:*}"; }

# Get tag: "docker.io/ollama/ollama:0.17.7" → "0.17.7"
image_tag() {
    local tag="${1##*:}"
    [ "$tag" = "$1" ] && echo "latest" || echo "$tag"
}

# Detect version from OCI label on a pulled image
detect_oci_version() {
    local image="$1"
    engine image inspect "$image" --format '{{index .Labels "org.opencontainers.image.version"}}' 2>/dev/null || true
}

# Update every file in FILES_TO_PATCH that contains old_image, replacing with new_image
patch_files() {
    local old_image="$1"
    local new_image="$2"

    # List of files to search and patch
    local -a targets=(
        "$SCRIPT_DIR/lib-homelab.sh"
        "$SCRIPT_DIR/update.sh"
    )

    # Add installed quadlet files
    for f in "$QUADLET_DIR"/*.container; do
        [ -f "$f" ] && targets+=("$f")
    done

    # Add repo quadlet files
    for f in "$PROJECT_DIR"/quadlets/*/*.container; do
        [ -f "$f" ] && targets+=("$f")
    done

    # Add repo and deployed compose files
    for f in "$PROJECT_DIR"/compose/*/*.yaml "$COMPOSE_DEPLOY_DIR"/*/*.yaml; do
        [ -f "$f" ] && targets+=("$f")
    done

    local patched=0
    for file in "${targets[@]}"; do
        if grep -qF "$old_image" "$file" 2>/dev/null; then
            # Use | as sed delimiter; image refs never contain |
            sed -i "s|${old_image}|${new_image}|g" "$file"
            echo -e "    ${DIM}Updated $(basename "$file")${NC}"
            patched=$((patched + 1))
        fi
    done

    [ "$patched" -eq 0 ] && echo -e "    ${DIM}(no files referenced ${old_image})${NC}"
}

# Pull latest for one image, detect version, update files.
# Sets global NEW_IMAGE to the resulting image ref.
NEW_IMAGE=""
upgrade_image() {
    local old_image="$1"

    # Skip locally-built images
    if [[ "$old_image" == localhost/* ]]; then
        echo -e "  ${YELLOW}Skipping local image:${NC} $old_image"
        NEW_IMAGE="$old_image"
        return
    fi

    local base
    base=$(image_base "$old_image")
    local latest_ref="${base}:latest"

    echo -e "  Pulling ${CYAN}${latest_ref}${NC}..."
    engine pull "$latest_ref"

    # Try OCI label first
    local ver
    ver=$(detect_oci_version "$latest_ref")

    # The label is not always the app version (e.g. ollama inherits the Ubuntu
    # base image's "24.04"), so only trust it if that tag exists in the
    # registry and resolves to the very same image as :latest.
    local new_image=""
    if [ -n "$ver" ]; then
        local candidate="${base}:${ver}"
        local latest_id cand_id
        latest_id=$(engine image inspect "$latest_ref" --format '{{.Id}}' 2>/dev/null || true)
        if engine pull -q "$candidate" &>/dev/null; then
            cand_id=$(engine image inspect "$candidate" --format '{{.Id}}' 2>/dev/null || true)
            if [ -n "$latest_id" ] && [ "$latest_id" = "$cand_id" ]; then
                new_image="$candidate"
                echo -e "  ${GREEN}Version detected:${NC} ${ver}"
            fi
        fi
        if [ -z "$new_image" ]; then
            echo -e "  ${YELLOW}Label version '${ver}' is not a valid tag for this image — ignoring${NC}"
        fi
    fi
    if [ -z "$new_image" ]; then
        new_image="$latest_ref"
        echo -e "  ${DIM}No usable version tag — keeping :latest${NC}"
    fi

    if [ "$old_image" = "$new_image" ]; then
        echo -e "  ${GREEN}Already at latest${NC} (${old_image})"
    else
        echo -e "  ${CYAN}${old_image}${NC} → ${GREEN}${new_image}${NC}"
        patch_files "$old_image" "$new_image"
    fi
    echo

    NEW_IMAGE="$new_image"
}

# ──────────────────────────────────────────────────────────────
# Per-stack upgrade logic
# ──────────────────────────────────────────────────────────────

upgrade_jupyterhub() {
    echo -e "${BOLD}Upgrading JupyterHub (local image rebuild)...${NC}"
    echo
    engine build -t localhost/jupyterhub-homelab:latest "$PROJECT_DIR/configs/jupyterhub/"
    echo -e "  ${GREEN}Rebuilt jupyterhub-homelab:latest${NC}"
    echo
    if is_docker; then
        compose_cmd jupyterhub up -d --force-recreate
    else
        systemctl --user stop jupyterhub.service 2>/dev/null || true
        podman rm -f jupyterhub 2>/dev/null || true
        systemctl --user start jupyterhub.service
    fi
    echo -e "  ${GREEN}jupyterhub.service restarted${NC}"
    echo
}

upgrade_stack() {
    local key="$1"

    if ! is_stack_installed "$key"; then
        echo -e "  ${DIM}${STACK_NAMES[$key]} is not installed — skipping${NC}"
        echo
        return
    fi

    # JupyterHub uses a local build
    if [ "$key" = "jupyterhub" ]; then
        upgrade_jupyterhub
        return
    fi

    echo -e "${BOLD}Upgrading ${STACK_NAMES[$key]}...${NC}"
    echo

    IFS=',' read -ra images <<< "${STACK_IMAGES[$key]}"
    for image in "${images[@]}"; do
        upgrade_image "$image"
    done

    echo "  Applying new images..."
    apply_stack "$key"
    echo -e "  ${GREEN}${STACK_NAMES[$key]} restarted${NC}"
    echo
}

# ──────────────────────────────────────────────────────────────
# Image cache cleanup
# ──────────────────────────────────────────────────────────────

prune_images() {
    echo "Cleaning image cache (dangling images)..."
    local output
    output=$(engine image prune -f 2>&1 || true)
    if [ -n "$output" ]; then
        echo "$output"
    else
        echo -e "  ${DIM}Nothing to prune${NC}"
    fi
    echo
}

# ──────────────────────────────────────────────────────────────
# Main menu
# ──────────────────────────────────────────────────────────────

upgrade_options=("Upgrade All")
for stack in "${STACK_ORDER[@]}"; do
    upgrade_options+=("${STACK_NAMES[$stack]}")
done

selected=""
if [ "$HAS_GUM" = true ]; then
    selected=$(printf '%s\n' "${upgrade_options[@]}" | gum filter \
        --header="Which stack would you like to upgrade?" \
        --header.foreground="111" --limit=1) || { echo "Cancelled."; exit 0; }
else
    echo -e "  ${BOLD}Which stack would you like to upgrade to latest?${NC}"
    echo
    echo -e "    ${CYAN}1${NC}) Upgrade All ${DIM}(pull latest for all stacks)${NC}"
    j=2
    for stack in "${STACK_ORDER[@]}"; do
        printf "    ${CYAN}%2d${NC}) %s\n" "$j" "${STACK_NAMES[$stack]}"
        j=$((j + 1))
    done
    echo -e "    ${DIM}q) Quit${NC}"
    echo
    read -rp "  Choose: " choice
    case "$choice" in
        1) selected="Upgrade All" ;;
        q|Q) echo "Bye."; exit 0 ;;
        *)
            if [[ "$choice" =~ ^[0-9]+$ ]] && \
               [ "$choice" -ge 2 ] && \
               [ "$choice" -le $(( ${#STACK_ORDER[@]} + 1 )) ]; then
                selected="${upgrade_options[$((choice - 1))]}"
            else
                echo "  Invalid choice."; exit 1
            fi ;;
    esac
fi

case "$selected" in
    "Upgrade All")
        load_config 2>/dev/null || true
        for stack in "${STACK_ORDER[@]}"; do
            if [ "${DEPLOYMENT_MODE:-single}" != "multi" ] || is_local_stack "$stack"; then
                upgrade_stack "$stack"
            fi
        done
        prune_images
        ;;
    *)
        for stack in "${STACK_ORDER[@]}"; do
            if [ "${STACK_NAMES[$stack]}" = "$selected" ]; then
                upgrade_stack "$stack"
                prune_images
                break
            fi
        done
        ;;
esac

ui_success "Upgrade complete"
