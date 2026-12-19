#!/usr/bin/env bash
# destroy.sh — Remove stacks and their data: containers, volumes, networks,
# images and definitions. Pick one installed stack, or all installed ones; data
# kept for a stack that isn't installed ("Remove a stack" → Keep data) stays.
# It asks before removing anything. The active runtime has to answer, so a
# stack is never taken for not installed because it couldn't be queried. Exits
# 1 when something couldn't be removed.
#
# Usage: ./scripts/destroy.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC2034  # read by destroy_stack in lib-ai-engineering-lab.sh
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

ui_header "AI-LAB — Destroy"

exit_if_no_runtime "destroy"
require_reachable_runtime

# Stack data is defined in lib-ai-engineering-lab.sh (single source of truth)

# destroy_stack is defined in lib-ai-engineering-lab.sh (shared with reset.sh)

# --- Destroy all (multi-server aware) ---
# Returns what destroy_stack does: 0 destroyed, 1 nothing done, 2 something left.

destroy_all() {
    load_config 2>/dev/null || true

    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
        echo -e "${CYAN}Destroying stacks assigned to this server (${THIS_SERVER})...${NC}"
        echo
    fi

    # Only installed stacks: one removed with its data kept isn't touched.
    local to_destroy=()
    for stack in "${installed[@]}"; do
        if [ "${DEPLOYMENT_MODE:-single}" != "multi" ] || is_local_stack "$stack"; then
            to_destroy+=("$stack")
        fi
    done

    if [ ${#to_destroy[@]} -eq 0 ]; then
        echo "No stacks to destroy on this server."
        return 1
    fi

    echo -e "  ${RED}╔══════════════════════════════════════════════╗${NC}"
    echo -e "  ${RED}║  This will destroy ALL installed stacks:    ║${NC}"
    for stack in "${to_destroy[@]}"; do
        printf "  ${RED}║${NC}    ${BOLD}%-40s${NC}${RED}║${NC}\n" "${STACK_NAMES[$stack]}"
    done
    echo -e "  ${RED}╚══════════════════════════════════════════════╝${NC}"
    echo
    if ! ui_confirm "Permanently delete all data of these stacks? This cannot be undone."; then
        echo "  Aborted."
        return 1
    fi
    echo -e "  ${YELLOW}Type YES to confirm:${NC}"
    local confirm_text
    if [ "$HAS_GUM" = true ]; then
        confirm_text=$(gum input --placeholder "Type YES" --width 20) || { echo "  Aborted."; return 1; }
    else
        read -rp "  > " confirm_text
    fi
    if [ "$confirm_text" != "YES" ]; then
        echo "  Aborted."
        return 1
    fi
    echo

    local -a incomplete=() destroyed=()
    for stack in "${to_destroy[@]}"; do
        if destroy_stack --no-confirm "$stack"; then
            destroyed+=("$stack")
        else
            incomplete+=("${STACK_NAMES[$stack]}")
        fi
    done
    # Fully removed stacks come off the server list (one write).
    [ ${#destroyed[@]} -eq 0 ] || drop_placements_here "${destroyed[@]}"
    if [ ${#incomplete[@]} -gt 0 ]; then
        ui_error "Not fully destroyed:"
        printf '    %s\n' "${incomplete[@]}"
        return 2
    fi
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
    padded=("${options[@]}")
    ui_pad_all padded
    selected=$(printf '%s\n' "${padded[@]}" | gum filter \
        --header="What would you like to destroy?" --header.foreground="111" --limit=1) || { echo "Cancelled."; exit 0; }
    selected=$(ui_rtrim "$selected")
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

# 0 destroyed, 1 declined, 2 something is left.
rc=1
if [ "$selected" = "Destroy ALL installed stacks" ]; then
    rc=0
    destroy_all || rc=$?
else
    for stack in "${installed[@]}"; do
        if [ "${STACK_NAMES[$stack]}" = "$selected" ]; then
            rc=0
            destroy_stack "$stack" || rc=$?
            [ "$rc" -ne 0 ] || drop_placements_here "$stack"
            break
        fi
    done
fi

case "$rc" in
    0) ui_success "Destroy complete" ;;
    2) ui_error "Destroy incomplete — see the warnings above."; exit 1 ;;
esac
