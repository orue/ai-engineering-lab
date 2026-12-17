#!/usr/bin/env bash
set -euo pipefail

# upgrade.sh — Upgrade a stack's images to the latest available version,
#               record the chosen versions as image pins outside the repo
#               (~/.config/ai-engineering-lab/image-pins), update the deployed quadlets or
#               compose files, clean the image cache, and restart services.
#               It never edits files in this repository, so `git pull` on the
#               server can't conflict with an upgrade. In the deployed
#               definitions it changes only the lab's stacks, on the active
#               runtime; your own quadlets and compose projects are left alone.
#               PostgreSQL's version is never changed (minor releases arrive
#               through update.sh).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

ui_header "AI-LAB — Upgrade to Latest"

exit_if_no_runtime "upgrade"

# ──────────────────────────────────────────────────────────────
# Image helpers
# ──────────────────────────────────────────────────────────────

# Strip tag: "docker.io/grafana/grafana:11.6.0" → "docker.io/grafana/grafana"
image_base() { echo "${1%:*}"; }

# Get tag: "docker.io/grafana/grafana:11.6.0" → "11.6.0"
image_tag() {
    local tag="${1##*:}"
    [ "$tag" = "$1" ] && echo "latest" || echo "$tag"
}

# Detect version from OCI label on a pulled image
detect_oci_version() {
    local image="$1"
    engine image inspect "$image" --format '{{index .Labels "org.opencontainers.image.version"}}' 2>/dev/null || true
}

# Record the new version and switch the deployed definitions to it. The
# repo's own files are left alone: the pin is applied whenever they're
# deployed again (stage_stack).
record_upgrade() {
    local old_image="$1"
    local new_image="$2"

    set_image_pin "$(pin_default_of "$old_image")" "$new_image"
    swap_stack_image "$old_image" "$new_image"
    echo -e "    ${DIM}Recorded in $AI_ENGINEERING_LAB_IMAGE_PINS${NC}"

    local -a targets=()
    local f
    while IFS= read -r f; do
        if grep -qF "$old_image" "$f"; then targets+=("$f"); fi
    done < <(deployed_stack_files)
    if [ ${#targets[@]} -eq 0 ]; then
        echo -e "    ${DIM}(no deployed files referenced ${old_image})${NC}"
        return
    fi
    replace_image_ref "$old_image" "$new_image" "${targets[@]}"
    for f in "${targets[@]}"; do
        echo -e "    ${DIM}Updated $f${NC}"
    done
}

# Pull latest for one image, detect version, update files.
upgrade_image() {
    local old_image="$1"

    if [[ "$old_image" == localhost/* ]]; then
        echo -e "  ${DIM}$old_image is built here: Update rebuilds it.${NC}"
        return 0
    fi

    if image_held "$old_image"; then
        local why="a new PostgreSQL major version can't start on the existing data"
        [[ "$old_image" == docker.io/library/mongo:* ]] &&
            why="MongoDB moves one major version at a time, by hand (docs/stacks/mongodb.md)"
        echo -e "  ${YELLOW}Keeping ${old_image}${NC} — ${why}, so Upgrade doesn't change its version."
        echo -e "  ${DIM}Minor releases arrive through Update (./scripts/update.sh).${NC}"
        echo
        return 0
    fi

    local base
    base=$(image_base "$old_image")
    local latest_ref="${base}:latest"

    echo -e "  Pulling ${CYAN}${latest_ref}${NC}..."
    engine pull "$latest_ref"

    # Try OCI label first
    local ver
    ver=$(detect_oci_version "$latest_ref")

    # The label is not always the app version (an image can inherit its base
    # image's label, e.g. an Ubuntu "24.04"), so only trust it if that tag exists in the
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
        record_upgrade "$old_image" "$new_image"
    fi
    echo
}

# ──────────────────────────────────────────────────────────────
# Per-stack upgrade logic
# ──────────────────────────────────────────────────────────────

upgrade_stack() {
    local key="$1"

    if ! is_stack_installed "$key"; then
        echo -e "  ${DIM}${STACK_NAMES[$key]} is not installed — skipping${NC}"
        echo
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
    padded=("${upgrade_options[@]}")
    ui_pad_all padded
    selected=$(printf '%s\n' "${padded[@]}" | gum filter \
        --header="Which stack would you like to upgrade?" \
        --header.foreground="111" --limit=1) || { echo "Cancelled."; exit 0; }
    selected=$(ui_rtrim "$selected")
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
