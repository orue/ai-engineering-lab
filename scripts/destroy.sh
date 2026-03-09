#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh"

ui_header "Homelab Containers — Destroy"

# Check prerequisites
if ! command -v podman &>/dev/null; then
    ui_error "podman is not installed."
    exit 1
fi

# Stack data is defined in lib-homelab.sh (single source of truth)

# --- Core function ---

# Usage: destroy_stack [--no-confirm] <stack_key>
destroy_stack() {
    local confirm_first=true
    if [ "${1:-}" = "--no-confirm" ]; then
        confirm_first=false
        shift
    fi

    local key="$1"
    local name="${STACK_NAMES[$key]}"
    local IFS=','
    local -a services=(${STACK_SERVICES[$key]})
    local -a volumes=(${STACK_VOLUMES[$key]})
    local -a quadlet_files=(${STACK_QUADLETS[$key]})
    local -a images=(${STACK_IMAGES[$key]})
    unset IFS

    if [ "$confirm_first" = true ]; then
        echo
        echo -e "  ${RED}╔══════════════════════════════════════════════╗${NC}"
        echo -e "  ${RED}║  This will permanently delete:              ║${NC}"
        printf "  ${RED}║${NC}  Stack:    ${BOLD}%-33s${NC}${RED}║${NC}\n" "$name"
        printf "  ${RED}║${NC}  Volumes:  ${DIM}%-33s${NC}${RED}║${NC}\n" "${volumes[*]}"
        printf "  ${RED}║${NC}  Images:   ${DIM}%-33s${NC}${RED}║${NC}\n" "${images[*]}"
        echo -e "  ${RED}╚══════════════════════════════════════════════╝${NC}"
        echo
        if ! ui_confirm "Permanently delete all data for ${name}?"; then
            echo "  Aborted."
            echo
            return 1
        fi
        echo
    fi

    echo "Destroying $name..."

    for svc in "${services[@]}"; do
        echo "  Stopping $svc..."
        systemctl --user stop "$svc" 2>/dev/null || true
        systemctl --user disable "$svc" 2>/dev/null || true
    done

    for f in "${quadlet_files[@]}"; do
        rm -f "$QUADLET_DIR/$f"
    done

    systemctl --user daemon-reload

    for vol in "${volumes[@]}"; do
        echo "  Removing volume $vol..."
        podman volume rm "$vol" 2>/dev/null || true
    done

    for img in "${images[@]}"; do
        echo "  Removing image $img..."
        podman rmi "$img" 2>/dev/null || true
    done

    echo -e "  ${GREEN}$name destroyed.${NC}"
    echo
}

# --- Destroy all (multi-server aware) ---

destroy_all() {
    load_config 2>/dev/null || true

    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
        echo -e "${CYAN}Destroying stacks assigned to this server (${THIS_SERVER})...${NC}"
        echo
    fi

    local to_destroy=()
    for stack in "${STACK_ORDER[@]}"; do
        if [ "${DEPLOYMENT_MODE:-single}" != "multi" ] || is_local_stack "$stack"; then
            to_destroy+=("$stack")
        fi
    done

    if [ ${#to_destroy[@]} -eq 0 ]; then
        echo "No stacks to destroy on this server."
        return
    fi

    echo -e "  ${RED}╔══════════════════════════════════════════════╗${NC}"
    echo -e "  ${RED}║  This will permanently destroy ALL stacks:  ║${NC}"
    for stack in "${to_destroy[@]}"; do
        printf "  ${RED}║${NC}    ${BOLD}%-40s${NC}${RED}║${NC}\n" "${STACK_NAMES[$stack]}"
    done
    echo -e "  ${RED}╚══════════════════════════════════════════════╝${NC}"
    echo
    if ! ui_confirm "Permanently delete ALL data? This cannot be undone."; then
        echo "  Aborted."
        return
    fi
    echo -e "  ${YELLOW}Type YES to confirm:${NC}"
    local confirm_text
    if [ "$HAS_GUM" = true ]; then
        confirm_text=$(gum input --placeholder "Type YES" --width 20) || { echo "  Aborted."; return; }
    else
        read -rp "  > " confirm_text
    fi
    if [ "$confirm_text" != "YES" ]; then
        echo "  Aborted."
        return
    fi
    echo

    for stack in "${to_destroy[@]}"; do
        destroy_stack --no-confirm "$stack"
    done
}

# --- Main menu ---

# Build list of installed stacks
installed=()
for stack in "${STACK_ORDER[@]}"; do
    if is_stack_installed "$stack"; then
        installed+=("$stack")
    fi
done

if [ ${#installed[@]} -eq 0 ]; then
    echo -e "${YELLOW}No stacks installed on this server.${NC}"
    exit 0
fi

options=()
for stack in "${installed[@]}"; do
    options+=("${STACK_NAMES[$stack]}")
done
options+=("Destroy ALL installed stacks")

selected=""
if [ "$HAS_GUM" = true ]; then
    selected=$(printf '%s\n' "${options[@]}" | gum filter \
        --header="What would you like to destroy?" --header.foreground="111" --limit=1) || { echo "Cancelled."; exit 0; }
else
    echo -e "  ${BOLD}What would you like to destroy?${NC}"
    echo
    j=1
    for opt in "${options[@]}"; do
        echo -e "    ${CYAN}$j${NC}) $opt"
        j=$((j + 1))
    done
    echo -e "    ${DIM}q) Quit${NC}"
    echo
    read -rp "  Choose: " choice
    case "$choice" in
        q|Q) echo "Bye."; exit 0 ;;
        *)
            if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le ${#options[@]} ]; then
                selected="${options[$((choice - 1))]}"
            else
                echo "  Invalid choice."; exit 1
            fi ;;
    esac
fi

destroyed=false
if [ "$selected" = "Destroy ALL installed stacks" ]; then
    destroy_all && destroyed=true
else
    for stack in "${installed[@]}"; do
        if [ "${STACK_NAMES[$stack]}" = "$selected" ]; then
            destroy_stack "$stack" && destroyed=true
            break
        fi
    done
fi

if [ "$destroyed" = true ]; then
    ui_success "Destroy complete"
fi
