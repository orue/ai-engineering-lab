#!/usr/bin/env bash
# ai-engineering-lab.sh — main entry point for AI-LAB.
#
# Opens an interactive menu to install, manage, back up and remove the
# container stacks on this server. Run it from anywhere:
#
#   ./ai-engineering-lab.sh              open the menu
#   ./ai-engineering-lab.sh --setup      re-run the server setup wizard
#   ./ai-engineering-lab.sh --help       show usage
#   ./ai-engineering-lab.sh --version    show the version
#
# Environment:
#   NO_COLOR=1                       plain output without colors
#   AI_ENGINEERING_LAB_NO_GUM=1      use the plain numbered menus even if gum is installed
#   AI_ENGINEERING_LAB_NO_STICKY=1   don't pin the header to the top of the terminal
set -euo pipefail

if [ -z "${BASH_VERSINFO:-}" ] || [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
    echo "ai-engineering-lab.sh needs bash 4 or newer (Ubuntu 24.04 ships bash 5)." >&2
    exit 1
fi

# Resolve symlinks so a link such as ~/bin/ai-engineering-lab -> repo/ai-engineering-lab.sh works.
PROJECT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
SCRIPT_DIR="$PROJECT_DIR/scripts"
QUADLET_DIR="$HOME/.config/containers/systemd"
REPO_URL="https://github.com/orue/ai-engineering-lab"

ai_engineering_lab_version() {
    local v
    v="$(cat "$PROJECT_DIR/VERSION" 2>/dev/null || echo "unknown")"
    if [ -d "$PROJECT_DIR/.git" ] && command -v git &>/dev/null; then
        local rev
        rev="$(git -C "$PROJECT_DIR" describe --tags --always --dirty 2>/dev/null || true)"
        [ -n "$rev" ] && [ "$rev" != "v$v" ] && v="$v ($rev)"
    fi
    echo "$v"
}

usage() {
    cat <<EOF
AI-LAB — container stacks for a home server (Podman or Docker).

Usage: ./ai-engineering-lab.sh [option]

Options:
  (none)         Open the interactive menu
  --setup        Re-run the server setup wizard (single or multi-server)
  -h, --help     Show this help
  -V, --version  Show the version

Environment:
  NO_COLOR=1                      Disable colors
  AI_ENGINEERING_LAB_NO_GUM=1     Use plain numbered menus even if gum is installed
  AI_ENGINEERING_LAB_NO_STICKY=1  Let the header scroll away instead of pinning it

Docs: $REPO_URL
EOF
}

# Flags that don't need the library are handled first, so they stay fast.
case "${1:-}" in
    -h|--help) usage; exit 0 ;;
    -V|--version) echo "AI-LAB $(ai_engineering_lab_version)"; exit 0 ;;
    ""|--setup) ;;
    *) echo "Unknown option: $1" >&2; echo >&2; usage >&2; exit 2 ;;
esac

# shellcheck source=scripts/lib-ai-engineering-lab.sh
source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

AI_ENGINEERING_LAB_VERSION="$(ai_engineering_lab_version)"

# ──────────────────────────────────────────────────────────────
# Small helpers
# ──────────────────────────────────────────────────────────────

quit() { echo; echo "  Bye."; exit 0; }

# Read one line from the terminal. Quits cleanly on end of input (Ctrl+D).
# Waits in 1-second slices: bash runs the resize (WINCH) trap only between
# reads, so this lets the header repaint while a prompt is open. Typed
# characters aren't lost — the terminal holds the line until Enter.
read_line() {
    local prompt="$1" __var="$2" __val="" __rc
    printf '%s' "$prompt"
    while true; do
        __rc=0
        read -r -t 1 __val || __rc=$?
        [ "$__rc" -eq 0 ] && break
        [ "$__rc" -gt 128 ] && continue   # timed out: keep waiting
        quit
    done
    printf -v "$__var" '%s' "$__val"
}

# Run a sub-script or function and report the result. A failure or Ctrl+C
# in the step returns to the menu instead of closing it. It always returns 0;
# the step's own status is left in STEP_RC.
STEP_RC=0
run_step() {
    local rc=0
    trap 'true' INT
    "$@" || rc=$?
    STEP_RC=$rc
    default_int_trap
    repaint_header
    echo
    case "$rc" in
        0) ui_success "Done." ;;
        130) ui_warning "Cancelled." ;;
        *) ui_error "Finished with errors (exit code $rc). See the output above." ;;
    esac
}

# Pick one entry from a list. Sets PICK to the 0-based index.
# Returns 1 when the user goes back (Esc in gum, "b" in plain mode).
# "q" quits the program from any list.
# Usage: pick "Header" "Option 1" "Option 2" ... && echo "${PICK}"
PICK=-1
WENT_BACK=false
pick() {
    local header="$1"; shift
    local -a opts=("$@")
    local n=${#opts[@]} i
    PICK=-1

    if [ "$HAS_GUM" = true ]; then
        local sel
        local h=$((n + 2)) max
        max=$(ui_max_height)
        [ "$h" -gt "$max" ] && h=$max
        local -a padded=("${opts[@]}")
        ui_pad_all padded
        sel=$(printf '%s\n' "${padded[@]}" | gum choose \
            --header="$header  (Esc to go back)" --height="$h") || { WENT_BACK=true; return 1; }
        for (( i=0; i<n; i++ )); do
            [ "${padded[$i]}" = "$sel" ] && { PICK=$i; return 0; }
        done
        return 1
    fi

    echo
    echo -e "  ${BOLD}${header}${NC}"
    echo
    for (( i=0; i<n; i++ )); do
        printf "   ${CYAN}%2d${NC}) %b\n" "$((i + 1))" "${opts[$i]}"
    done
    echo
    echo -e "    ${CYAN}b${NC}) Back    ${CYAN}q${NC}) Quit"
    echo
    local choice
    while true; do
        read_line "  Choose [1-$n, b, q]: " choice
        case "$choice" in
            b|B) WENT_BACK=true; return 1 ;;
            q|Q) quit ;;
        esac
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "$n" ]; then
            PICK=$((choice - 1))
            return 0
        fi
        echo -e "  ${YELLOW}!${NC} \"$choice\" is not an option. Enter a number from 1 to $n, b or q."
    done
}

# Pick any number of entries. Sets PICKED to the chosen 0-based indices.
# $1 header, $2 the indices pre-selected (space-separated), then the options.
# Options must be unique and hold no commas. Returns 1 when the user goes back.
# Usage: pick_many "Header" "0 1 2" "Option 1" "Option 2" ...
PICKED=()
pick_many() {
    local header="$1" pre=" $2 "; shift 2
    local -a opts=("$@")
    local n=${#opts[@]} i
    PICKED=()

    if [ "$HAS_GUM" = true ]; then
        local selected="" sel line h=$((n + 3)) max
        local -a padded=("${opts[@]}")
        max=$(ui_max_height)
        [ "$h" -gt "$max" ] && h=$max
        ui_pad_all padded
        for (( i=0; i<n; i++ )); do
            [[ "$pre" == *" $i "* ]] && selected+="${selected:+,}${padded[$i]}"
        done
        sel=$(printf '%s\n' "${padded[@]}" | gum choose --no-limit --selected="$selected" \
            --header="$header  (Space toggles, Enter confirms, Esc goes back)" --height="$h") \
            || { WENT_BACK=true; return 1; }
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            for (( i=0; i<n; i++ )); do
                [ "${padded[$i]}" = "$line" ] && PICKED+=("$i")
            done
        done <<< "$sel"
        return 0
    fi

    local -A on=()
    for (( i=0; i<n; i++ )); do [[ "$pre" == *" $i "* ]] && on[$i]=1; done
    local choice num
    while true; do
        echo
        echo -e "  ${BOLD}${header}${NC}"
        echo
        for (( i=0; i<n; i++ )); do
            printf "   ${CYAN}%2d${NC}) [%s] %b\n" "$((i + 1))" "$([ -n "${on[$i]:-}" ] && echo x || echo ' ')" "${opts[$i]}"
        done
        echo
        echo -e "    Type numbers to toggle them, ${CYAN}Enter${NC} to continue, ${CYAN}b${NC} back, ${CYAN}q${NC} quit"
        echo
        read_line "  Toggle: " choice
        case "$choice" in
            "") break ;;
            b|B) WENT_BACK=true; return 1 ;;
            q|Q) quit ;;
        esac
        for num in $choice; do
            if [[ "$num" =~ ^[0-9]+$ ]] && [ "$num" -ge 1 ] && [ "$num" -le "$n" ]; then
                if [ -n "${on[$((num - 1))]:-}" ]; then unset "on[$((num - 1))]"; else on[$((num - 1))]=1; fi
            else
                echo -e "  ${YELLOW}!${NC} \"$num\" is not an option."
            fi
        done
    done
    for (( i=0; i<n; i++ )); do [ -n "${on[$i]:-}" ] && PICKED+=("$i"); done
    return 0
}

# Plain mode doesn't strip ANSI codes from option labels; gum does not render
# them in a list. Keep labels plain and mark destructive ones in text.
DESTRUCTIVE_TAG="(destructive)"

# ──────────────────────────────────────────────────────────────
# Service state — one batched query per screen instead of one
# call per service, so redrawing the menu stays fast.
# ──────────────────────────────────────────────────────────────


# Is any stack installed? (Uses the states from refresh_states.)
any_stack_installed() {
    local stack
    for stack in "${STACK_ORDER[@]}"; do
        stack_installed "$stack" && return 0
    done
    return 1
}

stack_installed() {
    local svc
    local -a svcs
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$1]}"
    for svc in "${svcs[@]}"; do
        [ -n "${SVC_STATE[$svc]:-}" ] && return 0
    done
    return 1
}

state_icon() {
    case "${SVC_STATE[$1]:-}" in
        running) echo -e "${GREEN}●${NC}" ;;
        failed) echo -e "${RED}✗${NC}" ;;
        *) echo -e "${YELLOW}○${NC}" ;;
    esac
}

# ──────────────────────────────────────────────────────────────
# Header — the banner, Host and Runtime, pinned to the top of the
# terminal. Checks and Services print below it and scroll.
# ──────────────────────────────────────────────────────────────

_HOST="" _IP="" _OS="" _KERNEL="" _USER=""
read_host_info() {
    _HOST=$(hostname -s 2>/dev/null || hostname 2>/dev/null || true)
    _HOST="${_HOST:-unknown}"
    _IP=$(hostname -I 2>/dev/null | awk '{print $1}' || true)
    # shellcheck disable=SC1091
    _OS=$( (. /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-}") || true)
    _OS="${_OS:-unknown OS}"
    _KERNEL=$(uname -r 2>/dev/null || echo "unknown")
    _USER="${USER:-$(id -un)}"
}

# Label column for Checks and Services: a 10-character label, values from
# column 13, continuation lines indented to the same column.
HDR_INDENT="            "
hdr_line() {  # hdr_line <label> [value]
    printf '  %b%-10s%b' "$BOLD" "$1" "$NC"
    [ -n "${2:-}" ] && echo -ne "$2"
    echo
}
hdr_more() { echo -e "${HDR_INDENT}$1"; }

# "9ec7b48-dirty", or why there is no commit to show.
project_commit() {
    if [ ! -e "$PROJECT_DIR/.git" ]; then
        echo "no git checkout"
    elif ! command -v git &>/dev/null; then
        echo "git not installed"
    else
        git -C "$PROJECT_DIR" describe --always --dirty --abbrev=7 --exclude='*' 2>/dev/null \
            || git -C "$PROJECT_DIR" rev-parse --short HEAD 2>/dev/null || echo "unknown"
    fi
}

# "12d 4h", "3h 20m" or "7m" from /proc/uptime; empty if unknown.
uptime_short() {
    local s
    s=$(cut -d. -f1 /proc/uptime 2>/dev/null || true)
    [[ "$s" =~ ^[0-9]+$ ]] || return 0
    local d=$((s / 86400)) h=$((s % 86400 / 3600)) m=$((s % 3600 / 60))
    if [ "$d" -gt 0 ]; then echo "${d}d ${h}h"
    elif [ "$h" -gt 0 ]; then echo "${h}h ${m}m"
    else echo "${m}m"; fi
}

# Header values. They are queried live each time the main menu is shown
# (installs and upgrades change them) and kept for redraws in between —
# a resize or the next submenu repaints them without querying again.
HI_VERSION="" HI_COMMIT="" HI_UPTIME=""
HI_CPU="" HI_MEM="" HI_DISK=""            # percentages; empty if unknown
HI_MODE="" HI_MODE_COLOR=""
HI_RT_TEXT="" HI_RT_DOT="" HI_RT_MODE="" HI_RT_TAG="" HI_RT_OTHER="" HI_RT_OTHER_MODE=""
collect_header_info() {
    read_host_info
    load_config 2>/dev/null || true

    HI_VERSION=$(cat "$PROJECT_DIR/VERSION" 2>/dev/null || echo "?")
    HI_COMMIT=$(project_commit)
    HI_UPTIME=$(uptime_short)

    local cores
    cores=$(nproc 2>/dev/null || echo 1)
    HI_CPU=$(awk -v c="$cores" '{printf "%d", $1 / c * 100 + 0.5}' /proc/loadavg 2>/dev/null || true)
    HI_MEM=$(free -b 2>/dev/null | awk '/^Mem:/ && $2 > 0 {printf "%d", ($2 - $7) / $2 * 100 + 0.5}' || true)
    HI_DISK=$(df -P / 2>/dev/null | awk 'NR == 2 {sub(/%/, "", $5); print $5}' || true)

    case "${DEPLOYMENT_MODE:-}" in
        multi) HI_MODE="multi-server · ${THIS_SERVER:-?}" HI_MODE_COLOR="$CYAN" ;;
        single) HI_MODE="single server" HI_MODE_COLOR="$CYAN" ;;
        *) HI_MODE="single server" HI_MODE_COLOR="$DIM" ;;   # servers not configured yet
    esac

    # Runtime: both runtimes, the active one first and marked; empty before
    # setup. A missing one says "not installed".
    HI_RT_TEXT="" HI_RT_DOT="" HI_RT_MODE="" HI_RT_TAG="" HI_RT_OTHER="" HI_RT_OTHER_MODE=""
    runtime_chosen || return 0
    local name other over
    name=$(runtime_name "$AI_ENGINEERING_LAB_RUNTIME")
    if runtime_installed "$AI_ENGINEERING_LAB_RUNTIME"; then
        HI_RT_TEXT="$name $(runtime_version "$AI_ENGINEERING_LAB_RUNTIME")" HI_RT_TAG="(in use)"
        if [ "$RT_STATUS" = ok ] && [ "$STATES_KNOWN" = true ]; then HI_RT_DOT="$GREEN"
        else HI_RT_DOT="$YELLOW"; fi   # installed but not reachable: Checks says why
        if is_docker; then HI_RT_MODE="$DOCKER_MODE"; fi
    else
        HI_RT_TEXT="$name not installed" HI_RT_DOT="$RED" HI_RT_TAG="(active)"
    fi
    other=$(other_runtime)
    over=$(runtime_version "$other")
    HI_RT_OTHER="$(runtime_name "$other") ${over:-not installed}"
    if [ "$other" = docker ] && [ -n "$over" ]; then HI_RT_OTHER_MODE=$(recorded_docker_mode); fi
}

# Colors and glyphs only the header uses. Colors are blank when the library
# turned them off (NO_COLOR, TERM=dumb, not a terminal).
if [ -n "$NC" ]; then
    FRAME='\033[38;5;239m'                          # Catppuccin Surface1 (#494d64)
    BANNER_COLORS=(183 147 111 117 116 150)         # Mauve → Lavender → Blue → Sapphire → Teal → Green
else
    FRAME="" BANNER_COLORS=()
fi
# The original banner (thin box-drawing letters), one entry per row; each
# letter is 3 columns wide. It spells AI-LAB.
BANNER=("┌─┐ ┬    ┬  ┌─┐┌┐ " "├─┤ │ ── │  ├─┤├┴┐" "┴ ┴ ┴    ┴─┘┴ ┴└─┘")
FRAME_WIDTH=80      # the framed header needs this many columns
HDR_UTF8=false      # box drawing needs a UTF-8 locale; otherwise plain ASCII
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
    *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) HDR_UTF8=true ;;
esac
if [ "$HDR_UTF8" = true ]; then
    G_SEP=" · " G_DOT="●" G_ON="▰" G_OFF="▱" G_ELL="…" G_RULE="─"
else
    G_SEP=" - " G_DOT="*" G_ON="#" G_OFF="-" G_ELL="~" G_RULE="-"
fi

hrep() {  # hrep <char> <count>
    local s="" n="$2"
    [ "$n" -gt 0 ] || return 0
    printf -v s '%*s' "$n" ''
    printf '%s' "${s// /$1}"
}

# Header lines are built from colored segments within a column budget; a
# segment that doesn't fit is cut with an ellipsis, so lines never wrap.
_HP="" _HS="" _HROOM=0      # plain text, styled text, columns left
hseg() {  # hseg <color> <text>
    local c="$1" t="$2"
    [ "$_HROOM" -gt 0 ] || return 0
    if [ "${#t}" -gt "$_HROOM" ]; then t="${t:0:$((_HROOM - 1))}${G_ELL}"; fi
    _HP+="$t"
    _HS+="${c}${t}${NC}"
    _HROOM=$((_HROOM - ${#t}))
}

# A usage bar: green under 70%, yellow under 90%, red above.
hbar() {  # hbar <percent> <width>
    local pct="$1" n="$2" f=0 c="$GREEN"
    if [[ "$pct" =~ ^[0-9]+$ ]]; then
        f=$(((pct * n + 50) / 100))
        if [ "$f" -lt 1 ]; then f=1; fi
        if [ "$f" -gt "$n" ]; then f=$n; fi
        if [ "$pct" -ge 90 ]; then c="$RED"; elif [ "$pct" -ge 70 ]; then c="$YELLOW"; fi
    fi
    hseg "$c" "$(hrep "$G_ON" "$f")"
    hseg "$FRAME" "$(hrep "$G_OFF" $((n - f)))"
}

hv_host() {
    hseg "$BOLD" "$_HOST"
    if [ -n "$_IP" ]; then hseg "$DIM" "$G_SEP"; hseg "$CYAN" "$_IP"; fi
    hseg "$DIM" "$G_SEP"
    hseg "" "$_OS"
}

HDR_BAR=5
hv_usage_one() {  # hv_usage_one <name> <percent>
    hseg "$DIM" "$1 "
    hbar "$2" "$HDR_BAR"
    hseg "" " ${2:-?}%"
}
hv_usage() {
    hv_usage_one cpu "$HI_CPU"
    hseg "" "  "
    hv_usage_one mem "$HI_MEM"
    hseg "" "  "
    hv_usage_one disk "$HI_DISK"
}

# "● Podman 4.9.3 (in use) · Docker 27.3.1 rootless". Details are dropped,
# least useful first, until it fits: the modes, the patch version of the
# active runtime, then the other runtime's version ("not installed" becomes
# "no Podman").
hv_runtime() {
    [ -n "$HI_RT_TEXT" ] || return 0
    local text="$HI_RT_TEXT" mode="$HI_RT_MODE" omode="$HI_RT_OTHER_MODE" other="$HI_RT_OTHER"
    # Text length with the current choices; _HROOM is what's left after the label.
    _rt_fits() {
        local n=$(( 2 + ${#text} + 1 + ${#HI_RT_TAG} + ${#G_SEP} + ${#other} ))
        [ -n "$mode" ] && n=$(( n + 1 + ${#mode} ))
        [ -n "$omode" ] && n=$(( n + 1 + ${#omode} ))
        [ "$n" -le "$_HROOM" ]
    }
    _rt_fits || omode=""
    _rt_fits || mode=""
    if ! _rt_fits && [[ "$text" =~ ^(.*\ [0-9]+\.[0-9]+)\.[0-9]+$ ]]; then text="${BASH_REMATCH[1]}"; fi
    if ! _rt_fits; then
        if [[ "$other" == *" not installed" ]]; then other="no ${other%% *}"; else other="${other%% *}"; fi
        # With the shorter other part, the full version may fit again.
        local short="$text"
        text="$HI_RT_TEXT"
        _rt_fits || text="$short"
    fi
    hseg "$HI_RT_DOT" "$G_DOT "
    hseg "$BOLD" "$text"
    [ -n "$mode" ] && hseg "" " $mode"
    hseg "$GREEN" " $HI_RT_TAG"
    hseg "$DIM" "${G_SEP}${other}${omode:+ $omode}"
}

# One labeled row exactly <width> columns wide. Result in ROW_TEXT.
ROW_TEXT=""
hdr_row() {  # hdr_row <width> <label> <value-function>
    _HP="" _HS="" _HROOM="$1"
    hseg "$BOLD" "$(printf '%-9s' "$2")"
    "$3"
    ROW_TEXT="${_HS}$(hrep ' ' $(($1 - ${#_HP})))"
}

banner_row() {  # banner_row <0-2>: one banner row, a color per letter
    local row="${BANNER[$1]}" k out=""
    if [ ${#BANNER_COLORS[@]} -eq 0 ]; then printf '%s' "$row"; return 0; fi
    for k in 0 1 2 3 4 5; do
        out+="\033[38;5;${BANNER_COLORS[$k]}m${row:$((k * 3)):3}"
    done
    printf '%s' "${out}${NC}"
}

# Fills HDR_LINES for the current width from the HI_* values (no queries).
# 80+ columns with UTF-8: the banner in a rounded frame. Otherwise a compact
# one-line AI-LAB label. Both are 6 lines, the first one blank.
HDR_LINES=()
TERM_ROWS=24 TERM_COLS=80
render_header() {
    HDR_LINES=("")
    local tail=" ${HI_MODE}${HI_UPTIME:+${G_SEP}up ${HI_UPTIME}}"
    local tail_s=" ${HI_MODE_COLOR}${HI_MODE}${NC}${HI_UPTIME:+${DIM}${G_SEP}up ${HI_UPTIME}${NC}}"

    if [ "$HDR_UTF8" = true ] && [ "$TERM_COLS" -ge "$FRAME_WIDTH" ]; then
        local W=$FRAME_WIDTH i
        local -a labels=("Host" "" "Runtime") fns=(hv_host hv_usage hv_runtime)
        local tl="╭─ ◆ AI-LAB " tr=" v${HI_VERSION}${G_SEP}${HI_COMMIT} ─╮"
        local tr_s=" v${HI_VERSION}${DIM}${G_SEP}${HI_COMMIT}${NC}${FRAME} ─╮"
        HDR_LINES+=("${FRAME}╭─${NC} ${MAUVE}◆${NC} ${BOLD}AI-LAB${NC} ${FRAME}$(hrep ─ $((W - ${#tl} - ${#tr})))${NC}${tr_s}${NC}")
        HDR_BAR=5
        for i in 0 1 2; do
            hdr_row $((W - 4 - 18 - 2)) "${labels[$i]}" "${fns[$i]}"
            HDR_LINES+=("${FRAME}│${NC} $(banner_row "$i")  ${ROW_TEXT}${FRAME} │${NC}")
        done
        HDR_LINES+=("${FRAME}╰$(hrep ─ $((W - 1 - ${#tail} - 3)))${NC}${tail_s}${FRAME} ─╯${NC}")
    else
        local w=$((TERM_COLS - 3))
        if [ "$w" -lt 30 ]; then w=30; fi
        HDR_BAR=4
        _HP="" _HS="" _HROOM=$w
        hseg "${BOLD}${MAUVE}" "AI-LAB"
        hseg "" "  v${HI_VERSION}"
        hseg "$DIM" "${G_SEP}${HI_COMMIT}"
        HDR_LINES+=("  ${_HS}")
        hdr_row "$w" "Host" hv_host;       HDR_LINES+=("  ${ROW_TEXT}")
        hdr_row "$w" "" hv_usage;          HDR_LINES+=("  ${ROW_TEXT}")
        hdr_row "$w" "Runtime" hv_runtime; HDR_LINES+=("  ${ROW_TEXT}")
        HDR_LINES+=("  ${FRAME}$(hrep "$G_RULE" 2)${NC}${tail_s} ${FRAME}$(hrep "$G_RULE" $((w - 2 - ${#tail} - 1)))${NC}")
    fi
}

# The state of a stack on this server from refresh_states: running, partial,
# failed or stopped; empty when it isn't installed.
local_stack_state() {
    local svc st n=0 run=0 failed=0
    local -a svcs
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$1]}"
    for svc in "${svcs[@]}"; do
        st="${SVC_STATE[$svc]:-}"
        [ -n "$st" ] || continue
        n=$((n + 1))
        [ "$st" = running ] && run=$((run + 1))
        [ "$st" = failed ] && failed=$((failed + 1))
    done
    if [ "$n" -eq 0 ]; then echo ""
    elif [ "$failed" -gt 0 ]; then echo failed
    elif [ "$run" -eq "${#svcs[@]}" ]; then echo running
    elif [ "$run" -gt 0 ]; then echo partial
    else echo stopped
    fi
}

# Count of fixable server-list mismatches, for the "Correct the server list"
# entry; set by show_placement_mismatches each time the servers are drawn.
MISMATCH_FIXABLE=0

# Below the servers: stacks that run on one server while the list has them on
# another (or none), from the states already collected: no SSH. Separate
# copies (duplicate, unknown) can be deliberate and aren't shown.
show_placement_mismatches() {
    local stack state kind placed where line
    MISMATCH_FIXABLE=0
    this_server_listed || return 0
    for stack in "${STACK_ORDER[@]}"; do
        state=$(local_stack_state "$stack")
        [ "$state" != failed ] || state=partial
        PEER_STATE[$THIS_SERVER:$stack]="${state:-not-installed}"
    done
    if [ "$STATES_KNOWN" = true ]; then PEER_ANSWERED[$THIS_SERVER]=1
    else unset 'PEER_ANSWERED[$THIS_SERVER]'
    fi
    while read -r kind stack placed where; do
        case "$kind" in
            fixable)
                MISMATCH_FIXABLE=$((MISMATCH_FIXABLE + 1))
                if [ "$placed" = - ]; then line="the server list doesn't have it"
                else line="the server list has it on ${placed}"
                fi
                hdr_more "${YELLOW}!${NC} ${STACK_NAMES[$stack]} runs on ${where//,/, }, but ${line}" ;;
            several)
                hdr_more "${YELLOW}!${NC} ${STACK_NAMES[$stack]} runs on ${where//,/, }: a stack belongs on one server" ;;
        esac
    done < <(placement_mismatches)
    [ "$MISMATCH_FIXABLE" -eq 0 ] || hdr_more "${DIM}Choose \"Correct the server list\" in the menu to update it${NC}"
}

# Multi-server mode: one section per server with the stacks installed on it and
# their state, like the dashboard's overview, at the top of the scrolling area
# (kept out of the pinned header so its height never changes). The other
# servers are asked over SSH, at most every 90 seconds.
print_servers() {
    MISMATCH_FIXABLE=0
    [ "${DEPLOYMENT_MODE:-}" = "multi" ] || return 0
    if [ -n "${REGISTRY_ERROR:-}" ]; then
        hdr_more "${RED}Server registry can't be read:${NC} ${REGISTRY_ERROR}"
        echo
        return 0
    fi
    hdr_line "Servers"
    hdr_more "${GREEN}●${NC} running  ${YELLOW}●${NC} partial  ${YELLOW}○${NC} stopped  ${RED}✗${NC} failed"
    peer_states_fresh
    local cols=${COLUMNS:-$(tput cols 2>/dev/null || echo 80)}
    local name stack state icon cell mark ram total used n running other note longest col_width per i
    for name in "${SERVER_NAMES[@]}"; do
        local -a rows=()
        n=0 running=0 used=0 total=0 note="" other=0
        mark=""
        [ "$name" = "${THIS_SERVER:-}" ] && mark="  ${GREEN}← this server${NC}"
        if [ "$name" = "${THIS_SERVER:-}" ]; then
            total=$(host_ram_mb)
            if [ "$STATES_KNOWN" = false ]; then note="${YELLOW}states unknown${NC} ${DIM}— ${STATES_REASON}"; fi
        else
            if [ -z "${PEER_ANSWERED[$name]:-}" ]; then
                note="${RED}no answer${NC} ${DIM}— SSH as ${SERVER_SSH_USER[$name]}, or no current repo at ${SERVER_REPO[$name]}"
            else
                total=$(sed -n 's/^ram_total_mb=//p' "$AI_ENGINEERING_LAB_SERVER_PROFILES/$name" 2>/dev/null | head -1)
                [[ "$total" =~ ^[0-9]+$ ]] || total=0
            fi
        fi
        if [ -z "$note" ]; then
            for stack in "${STACK_ORDER[@]}"; do
                if [ "$name" = "${THIS_SERVER:-}" ]; then
                    state=$(local_stack_state "$stack")
                else
                    state="${PEER_STATE[$name:$stack]:-}"
                    case "$state" in running | partial | stopped) ;; *) state="" ;; esac
                fi
                [ -n "$state" ] || continue
                n=$((n + 1))
                [ "$state" = running ] && running=$((running + 1))
                used=$((used + ${STACK_RAM_MB[$stack]:-0}))
                case "$state" in
                    running) icon="${GREEN}●${NC}" ;;
                    failed) icon="${RED}✗${NC}" ;;
                    partial) icon="${YELLOW}●${NC}" ;;
                    *) icon="${YELLOW}○${NC}" ;;
                esac
                rows+=("${icon}|${STACK_NAMES[$stack]:-$stack}|$state")
            done
        fi
        ram=""
        if [ -z "$note" ] && [ "$n" -gt 0 ]; then
            ram="$(_gb "$used") GB"
            [ "${total:-0}" -gt 0 ] && ram+=" of $(_gb "$total") GB"
            ram+=" RAM (estimated)"
        fi
        local summary="$note"
        if [ -z "$note" ]; then
            if [ "$n" -eq 0 ]; then summary="${DIM}no stacks installed"
            else summary="${DIM}${running} of ${n} running · ${ram}"
            fi
        fi
        [ "$name" = "${SERVER_NAMES[0]}" ] || echo
        hdr_more "${BOLD}${name}:${NC}  ${SERVER_ADDR[$name]}  ${summary}${NC}${mark}"
        [ "$n" -gt 0 ] || continue
        longest=0
        for cell in "${rows[@]}"; do
            IFS='|' read -r icon stack state <<< "$cell"
            [ "${#stack}" -gt "$longest" ] && longest=${#stack}
        done
        col_width=$((longest + 3))
        per=$(( (cols - ${#HDR_INDENT} - 4) / col_width ))
        [ "$per" -ge 1 ] || per=1
        [ "$per" -le 3 ] || per=3
        local line=""
        for (( i=0; i<${#rows[@]}; i++ )); do
            IFS='|' read -r icon stack state <<< "${rows[$i]}"
            local tag=""
            [ "$state" = running ] || tag=" $state"
            line+="$(printf '%b %s%b%*s' "$icon" "$stack" "${DIM}${tag}${NC}" $((col_width - ${#stack} - ${#tag} - 2)) '')"
            if [ $(( (i + 1) % per )) -eq 0 ] || [ "$i" -eq $(( ${#rows[@]} - 1 )) ]; then
                hdr_more "  ${line}"
                line=""
            fi
        done
    done
    show_placement_mismatches
    local unsynced
    if ! this_server_listed; then
        hdr_more "${YELLOW}This server (${THIS_SERVER:-not set}) isn't in the server list:${NC} Set up multi-server mode → Join"
    elif [ "${REGISTRY_SOURCE:-}" = legacy ]; then
        hdr_more "${YELLOW}Older server layout:${NC} Set up multi-server mode once to share it with the other servers"
    fi
    unsynced=$(get_state REGISTRY_UNSYNCED 2>/dev/null || true)
    [ -z "$unsynced" ] || hdr_more "${YELLOW}Server list not copied to:${NC} ${unsynced} — Sync server list"
    echo
}

# ──────────────────────────────────────────────────────────────
# Pinning — a terminal scroll region keeps the header on screen
# while menus, prompts and command output scroll below it.
# Falls back to a header that scrolls away when the output isn't a
# terminal, the terminal can't set a scroll region, it is shorter
# than 20 rows, or AI_ENGINEERING_LAB_NO_STICKY is set.
# ──────────────────────────────────────────────────────────────

STICKY=false    # a scroll region is set right now

term_size() {
    local r="" c=""
    read -r r c < <(stty size </dev/tty 2>/dev/null) || true
    if [[ "$r" =~ ^[0-9]+$ ]] && [ "$r" -gt 0 ]; then
        TERM_ROWS=$r TERM_COLS=$c
    else
        TERM_ROWS=$(tput lines 2>/dev/null || echo 24)
        TERM_COLS=$(tput cols 2>/dev/null || echo 80)
    fi
}

can_pin() {
    [ -z "${AI_ENGINEERING_LAB_NO_STICKY:-}" ] && [ -t 0 ] && [ -t 1 ] && [ "${TERM:-dumb}" != "dumb" ] \
        && [ "$TERM_ROWS" -ge 20 ] && tput csr 0 1 >/dev/null 2>&1
}

# Limit scrolling to the rows under the header. gum lists are capped to
# AI_ENGINEERING_LAB_ROWS (see ui_max_height), also in sub-scripts.
set_region() {
    tput csr "${#HDR_LINES[@]}" $((TERM_ROWS - 1))
    STICKY=true
    export AI_ENGINEERING_LAB_ROWS=$((TERM_ROWS - ${#HDR_LINES[@]}))
}

unpin() {
    if [ "$STICKY" = true ]; then tput csr 0 $((TERM_ROWS - 1)) 2>/dev/null || true; fi
    STICKY=false
    unset AI_ENGINEERING_LAB_ROWS
}

# Start a screen: clear it, draw the header and put the cursor under it.
draw_header() {
    term_size
    render_header
    if can_pin; then
        tput csr 0 $((TERM_ROWS - 1))
        tput clear
        printf '%b\n' "${HDR_LINES[@]}"
        set_region
        tput cup "${#HDR_LINES[@]}" 0
    else
        unpin
        if [ -t 1 ]; then clear 2>/dev/null || true; fi
        printf '%b\n' "${HDR_LINES[@]}"
    fi
}

# Repaint the header in place, keeping what's below it and the cursor.
# Used after a resize and after a command that may have reset the scroll
# region (an editor, a pager, apt's progress bar).
repaint_header() {
    [ "$STICKY" = true ] || return 0
    term_size
    if ! can_pin; then unpin; return 0; fi
    render_header
    local i
    printf '\e7'                                    # save the cursor
    tput csr 0 $((TERM_ROWS - 1))
    for i in "${!HDR_LINES[@]}"; do
        tput cup "$i" 0
        printf '%b\033[K' "${HDR_LINES[$i]}"
    done
    set_region                                      # moves the cursor home…
    printf '\e8'                                    # …so put it back
}

# Leave the terminal as we found it: full-screen scrolling, cursor shown.
restore_terminal() {
    if [ "$STICKY" = true ]; then
        printf '\e7'
        tput csr 0 $((TERM_ROWS - 1)) 2>/dev/null || true
        printf '\e8'
        STICKY=false
    fi
    tput cnorm 2>/dev/null || true
}

# Ctrl+C outside a running step quits; a step sets its own INT trap and
# calls default_int_trap when it's done.
default_int_trap() { trap 'exit 130' INT; }

# Is the active runtime set up and installed?
runtime_in_use() { runtime_chosen && runtime_installed "$AI_ENGINEERING_LAB_RUNTIME"; }

# Checks for what is installed or configured, with a hint for each problem.
# Nothing installed or configured → the label alone.
print_checks() {
    local -a parts=() hints=()
    local ok="${GREEN}✓${NC}" warn="${YELLOW}!${NC}" fail="${RED}✗${NC}"
    local rt="Podman"
    is_docker && rt="Docker"

    case "$RT_STATUS" in
        not-chosen)
            # Before setup: nothing to check unless a runtime is already here.
            local rt_found=""
            runtime_installed podman && rt_found="Podman"
            runtime_installed docker && rt_found="${rt_found:+$rt_found and }Docker"
            if [ -n "$rt_found" ]; then
                parts+=("$warn no runtime set up")
                hints+=("${rt_found} installed; choose Container runtime → \"Set up runtime\" to pick the active runtime")
            fi ;;
        missing)
            local problem
            problem=$(runtime_problem)
            parts+=("$fail ${rt} not installed")
            hints+=("$(head -1 <<< "$problem")" "$(tail -1 <<< "$problem")") ;;
        daemon-down)
            parts+=("$fail Docker not running")
            if [ "$DOCKER_MODE" = "rootless" ]; then hints+=("Start it: systemctl --user start docker")
            else hints+=("Start it: sudo systemctl start docker"); fi ;;
        needs-sudo)
            parts+=("$warn Docker needs sudo")
            hints+=("Log out and back in so your docker group membership applies") ;;
        no-user-systemd)
            parts+=("$fail no systemd user session")
            hints+=("Log in as ${_USER} directly (SSH or console), not via su or sudo") ;;
        *)
            local ready="${rt} running"
            is_docker || ready="Podman ready"   # no daemon to run
            if [ "$STATES_KNOWN" = true ]; then parts+=("$ok ${ready}")
            else parts+=("$warn ${rt} not responding"); hints+=("Status unknown: ${STATES_REASON}"); fi ;;
    esac

    if runtime_in_use && { ! is_docker || [ "$DOCKER_MODE" = "rootless" ]; }; then
        if [ -e "/var/lib/systemd/linger/$_USER" ]; then parts+=("$ok lingering")
        else parts+=("$fail lingering off"); hints+=("Services won't start at boot: sudo loginctl enable-linger $_USER"); fi
    fi

    # A removal that didn't pass verification (of the active runtime while it
    # still runs — once it's gone, the "missing" case above says the same — or
    # of the inactive one).
    local pending_rm
    pending_rm=$(pending_removal_runtime)
    if [ -n "$pending_rm" ] && runtime_installed "$pending_rm"; then
        parts+=("$warn runtime removal unfinished")
        hints+=("Choose Container runtime → \"Remove runtime\" again to finish removing $(runtime_name "$pending_rm")")
    fi

    # A runtime switch that was interrupted.
    if switch_pending; then
        parts+=("$fail runtime switch unfinished")
        hints+=("Choose Container runtime → \"Roll back unfinished switch\" to return to the previous runtime")
    fi

    # .env matters once a runtime is chosen (before that, as on a fresh server,
    # Checks stays empty even if a kept .env is there).
    if ! runtime_chosen; then
        :
    elif [ -f "$AI_ENGINEERING_LAB_ENV_FILE" ]; then
        if grep -q '=changeme_' "$AI_ENGINEERING_LAB_ENV_FILE" 2>/dev/null; then
            parts+=("$warn default passwords"); hints+=("Replace the changeme_* values: choose \"Edit settings (.env)\"")
        else
            parts+=("$ok .env")
        fi
    elif runtime_in_use; then
        parts+=("$warn no .env"); hints+=("Create your settings file: choose \"Edit settings (.env)\"")
    fi

    # Deployed definitions of stacks this project no longer has: nothing
    # else in the menu sees them, and their containers may still be running.
    local n_left
    n_left=$(leftover_definitions | wc -l)
    if [ "$n_left" -gt 0 ]; then
        parts+=("$warn leftovers of removed stacks")
        hints+=("${n_left// /} deployed file(s) no stack uses any more: choose Uninstall / Reset → \"Remove leftovers\"")
    fi

    # First run on a machine with a runtime and no stacks.
    if runtime_in_use && [ "$STATES_KNOWN" = true ] && [ "$RT_STATUS" = ok ] && ! any_stack_installed; then
        hints+=("No stacks yet: choose \"Install a stack\" to pick what to set up")
    fi

    # The saved server scan. Only checked here: the menu never scans on its own.
    if runtime_chosen; then
        local scan
        scan=$(server_profile_status)
        case "$scan" in
            missing) hints+=("No server scan yet: choose \"Scan this server\"") ;;
            stale*) hints+=("Server scan is out of date (${scan#stale }): choose \"Scan this server\"") ;;
        esac
    fi

    # An exposed server whose ports are still open on every interface.
    if publishes_everywhere && [ "$(publish_address)" != 0.0.0.0 ] && [ "$(server_profile_status)" != missing ] \
        && [ "$(server_exposure)" = public ] && lab_has_deployments; then
        hints+=("Ports are open on every interface and this server may face the internet: choose \"Network access\"")
    fi

    # The last backup run, once there is one: a failed run or a stale schedule is flagged.
    local bk
    bk=$(backup_last_summary)
    if [ -n "$bk" ]; then
        if [ "${bk%%|*}" = ok ]; then
            parts+=("$ok ${bk#*|}")
        else
            parts+=("$warn ${bk#*|}")
            hints+=("Check it: choose \"Backup settings & schedule\" → \"Last result and next run\"")
        fi
    fi

    [ "$HAS_GUM" = true ] && parts+=("$ok gum")

    local line="" p
    for p in "${parts[@]}"; do line+="${p}   "; done
    hdr_line "Checks" "${line%   }"
    for p in "${hints[@]}"; do hdr_more "${DIM}→ ${p}${NC}"; done
}

# Installed services in three columns. No stacks → the label alone.
print_services() {
    if [ "$STATES_KNOWN" = false ]; then
        hdr_line "Services" "${YELLOW}unknown${NC} ${DIM}— ${STATES_REASON}${NC}"
        return
    fi

    local -a items=()
    local running=0 stopped=0 failed=0 stacks=0 stack svc
    local -a svcs
    for stack in "${STACK_ORDER[@]}"; do
        stack_installed "$stack" || continue
        stacks=$((stacks + 1))
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do
            case "${SVC_STATE[$svc]:-}" in
                running) running=$((running + 1)) ;;
                failed) failed=$((failed + 1)) ;;
                stopped) stopped=$((stopped + 1)) ;;
                *) continue ;;
            esac
            local label port
            label="$(service_display_name "$svc")"
            port="$(service_port "$svc")"
            items+=("$(state_icon "$svc")|${label}|${port}")
        done
    done

    if [ "$stacks" -eq 0 ]; then
        hdr_line "Services"
        return
    fi

    local summary="${running} running"
    [ "$stopped" -gt 0 ] && summary+=", ${stopped} stopped"
    [ "$failed" -gt 0 ] && summary+=", ${RED}${failed} failed${NC}${DIM}"
    hdr_line "Services" "${DIM}${summary} · ${stacks} of ${#STACK_ORDER[@]} stacks installed${NC}"
    hdr_more "${DIM}${GREEN}●${NC}${DIM} running  ${YELLOW}○${NC}${DIM} stopped  ${RED}✗${NC}${DIM} failed${NC}"

    local i col
    for (( i=0; i<${#items[@]}; i+=3 )); do
        local row=""
        for col in 0 1 2; do
            local idx=$((i + col))
            [ "$idx" -lt "${#items[@]}" ] || break
            local icon label port text
            IFS='|' read -r icon label port <<< "${items[$idx]}"
            text="$label"
            [ -n "$port" ] && text+=" :$port"
            row+="$(printf '%b %-22s ' "$icon" "$text")"
        done
        hdr_more "$row"
    done
}

# ──────────────────────────────────────────────────────────────
# Full prerequisite check (startup and "Container runtime" menu)
# ──────────────────────────────────────────────────────────────

check_prerequisites() {
    local ok=true problem
    problem=$(runtime_problem)
    if [ -n "$problem" ]; then
        ui_error "$(head -1 <<< "$problem")"
        echo "    $(tail -1 <<< "$problem")"
        return 1
    fi
    ui_success "$(runtime_label) — the active runtime"

    if is_docker; then
        if engine info &>/dev/null; then
            ui_success "Docker daemon reachable"
        else
            ui_error "Docker daemon not reachable"
            ok=false
        fi
        if engine compose version &>/dev/null; then
            ui_success "docker compose plugin"
        else
            ui_error "docker compose plugin missing"
            ok=false
        fi
    fi

    if ! is_docker || [ "$DOCKER_MODE" = "rootless" ]; then
        local linger_info
        linger_info=$(loginctl show-user "${USER:-$(id -un)}" 2>/dev/null) || linger_info=""
        if [[ $linger_info == *"Linger=yes"* ]]; then
            ui_success "User lingering enabled"
        else
            ui_error "User lingering not enabled — run: sudo loginctl enable-linger ${USER:-$(id -un)}"
            ok=false
        fi
    fi

    if ! is_docker; then
        if systemctl --user is-active podman.socket &>/dev/null; then
            ui_success "Podman socket active"
        else
            ui_warning "Podman socket not active — run: systemctl --user enable --now podman.socket"
        fi
        if systemctl --user is-enabled podman-auto-update.timer &>/dev/null; then
            ui_success "Auto-update timer enabled"
        elif systemctl --user enable --now podman-auto-update.timer &>/dev/null; then
            ui_success "Auto-update timer enabled (just now)"
        else
            ui_warning "Auto-update timer not enabled — run: systemctl --user enable --now podman-auto-update.timer"
        fi
    fi

    mkdir -p "$QUADLET_DIR"

    if [ -f "$AI_ENGINEERING_LAB_ENV_FILE" ]; then
        ui_success "Settings file found ($AI_ENGINEERING_LAB_ENV_FILE)"
        validate_env "$AI_ENGINEERING_LAB_ENV_FILE"
    else
        ui_warning "No settings file yet — choose \"Edit settings (.env)\" to create it"
    fi

    [ "$ok" = true ]
}

# ──────────────────────────────────────────────────────────────
# Actions
# ──────────────────────────────────────────────────────────────

# Label for a stack in a list: name, description, install/assignment state.
stack_label() {
    local stack="$1"
    local label
    label=$(printf '%-16s %s' "${STACK_NAMES[$stack]}" "${STACK_DESCRIPTIONS[$stack]:-}")
    if stack_installed "$stack"; then
        label+="  [installed]"
    fi
    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ] && ! is_local_stack "$stack"; then
        label+="  [assigned to $(stack_server_name "$stack")]"
    fi
    echo "$label"
}

stack_server_name() {
    local server
    server=$(server_of_stack "$1")
    echo "${server:-no server}"
}

# Is a runtime ready for installs? Podman (and rootless Docker) need
# lingering so services start at boot; Docker needs its daemon and the
# compose plugin. Prints what's missing.
runtime_ready() {
    local missing=()
    case "$(runtime_status)" in
        daemon-down) missing+=("the Docker daemon isn't running") ;;
        no-user-systemd) missing+=("there's no systemd user session") ;;
    esac
    if is_docker && ! engine compose version &>/dev/null; then
        missing+=("the docker compose plugin is missing")
    fi
    if ! is_docker || [ "$DOCKER_MODE" = "rootless" ]; then
        [ -e "/var/lib/systemd/linger/${USER:-$(id -un)}" ] || missing+=("lingering is off")
    fi
    [ ${#missing[@]} -eq 0 ] && return 0
    local joined
    printf -v joined '%s, ' "${missing[@]}"
    echo "${joined%, }"
    return 1
}

# Run the recorded (or, during setup, the chosen) runtime's setup script,
# then re-read the record it wrote. Usage: run_runtime_setup podman|docker [rootful|rootless]
run_runtime_setup() {
    local rt="$1" mode="${2:-}" rc=0
    local -a args=()
    [ "$rt" = docker ] && [ -n "$mode" ] && args+=(--mode "$mode")
    trap 'true' INT
    "$SCRIPT_DIR/setup-${rt}.sh" "${args[@]}" || rc=$?
    default_int_trap
    echo
    reload_runtime_config
    if [ "$rc" -ne 0 ] || ! runtime_chosen || ! runtime_installed "$rt"; then
        ui_error "$(runtime_name "$rt") setup didn't finish. Fix the problem above, then try again."
        return 1
    fi
    if [ "$AI_ENGINEERING_LAB_RUNTIME" = "$rt" ]; then
        ui_success "$(runtime_label) is set up as the active runtime."
    else
        ui_success "$(runtime_label_of "$rt") is installed; $(runtime_name "$AI_ENGINEERING_LAB_RUNTIME") stays the active runtime."
        echo -e "  ${DIM}Switch to it with Container runtime → \"Switch active runtime\".${NC}"
    fi
}

# Setup's first step: pick the starting (active) runtime, before anything
# else is installed. An installed runtime is offered as the default; with
# both installed, one is picked and the other stays installed (switch to it
# later with "Switch active runtime"). Returns non-zero if the user backs out
# or setup fails.
choose_project_runtime() {
    local pv dv
    pv=$(runtime_version podman)
    dv=$(runtime_version docker)
    local -a labels=() rts=() modes=()
    add_opt() { labels+=("$1"); rts+=("$2"); modes+=("${3:-}"); }

    if [ -n "$dv" ] && [ -z "$pv" ]; then
        add_opt "Docker ${dv} ($(detect_docker_mode)) — already installed (default)" docker "$(detect_docker_mode)"
    fi
    if [ -n "$pv" ]; then
        add_opt "Podman ${pv} — already installed$([ -z "$dv" ] && echo " (default)")" podman
    else
        add_opt "Podman — rootless; stacks run as systemd services (recommended; will be installed)" podman
    fi
    if [ -n "$dv" ] && [ -n "$pv" ]; then
        add_opt "Docker ${dv} ($(detect_docker_mode)) — already installed" docker "$(detect_docker_mode)"
    elif [ -z "$dv" ]; then
        add_opt "Docker (rootful) — Docker's standard system daemon (will be installed)" docker rootful
        add_opt "Docker (rootless) — a per-user Docker daemon (will be installed)" docker rootless
    fi

    echo "  Pick the runtime the stacks start on. You can install the other one later and"
    echo "  switch (Container runtime → Switch active runtime)."
    [ -n "$pv" ] && [ -n "$dv" ] && echo "  Both are installed; the one you don't pick stays installed, unused until you switch."
    pick "Which container runtime should this project start with?" "${labels[@]}" || return 1
    local rt="${rts[$PICK]}" mode="${modes[$PICK]}"
    echo
    ui_confirm "Use $(runtime_name "$rt")${mode:+ ($mode)} for this project?" "Yes" || { echo "  Cancelled."; return 1; }
    echo
    run_runtime_setup "$rt" "$mode"
}

# First step of every install: make sure the active runtime is set up.
# Before setup, it asks for the runtime; afterwards it only checks the
# recorded one. Returns non-zero to stop the install.
prepare_install_runtime() {
    if ! runtime_chosen; then
        choose_project_runtime || return 1
        refresh_states
        echo
        return 0
    fi

    local problem
    problem=$(runtime_problem)
    if [ -n "$problem" ]; then
        ui_error "$(head -1 <<< "$problem")"
        echo "    $(tail -1 <<< "$problem")"
        return 1
    fi

    echo -e "  Runtime: ${BOLD}$(runtime_label)${NC}"
    local missing
    if ! missing=$(runtime_ready); then
        ui_warning "$(runtime_label) isn't fully set up: ${missing}."
        if ui_confirm "Run the $(runtime_name "$AI_ENGINEERING_LAB_RUNTIME") setup script to finish setting it up?" "Yes"; then
            echo
            run_runtime_setup "$AI_ENGINEERING_LAB_RUNTIME" "$( is_docker && echo "$DOCKER_MODE" )" || return 1
            refresh_states
        else
            echo -e "  ${DIM}Continuing; the install will stop if it can't run.${NC}"
        fi
    fi
    echo
}

# Fill REC_* for this server, offering a scan when there is no current one.
# Returns non-zero when there are no recommendations (the scan was declined or
# failed): the install menus then list the stacks in catalog order.
load_recommendations() {
    local status present="" stack
    status=$(server_profile_status)
    if [ "$status" != ok ]; then
        case "$status" in
            missing) echo "  This server hasn't been scanned yet." ;;
            *) echo "  The server scan is out of date (${status#stale })." ;;
        esac
        ui_confirm "Scan it now, to see what fits? (a few seconds, changes nothing)" Yes || return 1
        if ! "$SCRIPT_DIR/scan-server.sh" --profile > /dev/null; then
            ui_warning "The scan failed: showing the stacks without recommendations."
            return 1
        fi
    fi
    if [ "$STATES_KNOWN" = true ]; then
        for stack in "${STACK_ORDER[@]}"; do
            stack_installed "$stack" && present+="${present:+,}$stack"
        done
    else
        present=-
    fi
    recommend_stacks "$AI_ENGINEERING_LAB_PROFILE" "$present" "$(stacks_elsewhere)" "$(external_stacks)"
}

# Several servers: no stack is recommended anywhere. The menu says what
# installing each would do to this server's RAM, and warns before it exceeds it.
multi_server_menu() { registry_multi_file; }

# Run a command that talks to other servers, so that Ctrl+C stops it and
# returns 130 instead of closing the menu.
run_guarded() {
    local rc=0 hit=0
    trap 'hit=1' INT
    "$@" || rc=$?
    default_int_trap
    [ "$hit" -eq 0 ] || return 130
    return "$rc"
}

# Warn when installing a stack here would exceed this server's capacity; ask
# before going on.
confirm_capacity() {
    local stack="$1" name="${STACK_NAMES[$1]}"
    [ "${REC_HERE[$stack]:-}" = over ] || return 0
    echo
    ui_warning "Installing $name on this server would exceed its capacity:"
    echo "      ${REC_HERE_WHY[$stack]}"
    echo "  This server may run out of memory, or $name and the stacks already running here may slow down or be stopped."
    ui_confirm "Install anyway?"
}

# Before changing the server list, make sure no other server has a newer one,
# so nothing is installed against an outdated list.
list_current_or_cancel() {
    local rc=0
    echo -e "  ${DIM}Checking the other servers' server lists...${NC}"
    run_guarded check_registry_current || rc=$?
    [ "$rc" -eq 0 ] && return 0
    [ "$rc" -eq 130 ] || echo "  Nothing was installed."
    return 1
}

# Multi-server mode: decide what installing a stack here does to the server
# list, asking where it matters. Sets PLACE_AFTER=true when the stack should be
# placed on this server once its installer succeeds. Returns 1 when cancelled.
PLACE_AFTER=false
confirm_placement() {
    local stack="$1" name="${STACK_NAMES[$1]}" where state rc=0
    PLACE_AFTER=false
    stack_per_server "$stack" && return 0
    this_server_listed || return 0
    where=$(server_of_stack "$stack")
    if [ -z "$where" ]; then
        echo
        echo "  The server list doesn't have $name yet: it will be added for this server (${THIS_SERVER})."
        list_current_or_cancel || return 1
        PLACE_AFTER=true
        return 0
    fi
    [ "$where" != "$THIS_SERVER" ] || return 0

    echo
    echo -e "  ${DIM}Asking $where whether it has $name...${NC}"
    run_guarded probe_other_stacks || rc=$?
    if [ "$rc" -ne 0 ]; then
        PEER_PROBED_AT=0   # an interrupted probe may have cached every server as unreachable
        return 1
    fi
    state="unknown"
    [ -z "${PEER_ANSWERED[$where]:-}" ] || state="${PEER_STATE[$where:$stack]:-unknown}"
    case "$state" in
        not-installed)
            ui_warning "The server list has $name on $where, but it isn't installed there."
            echo "  It starts here without any data that may have been kept on $where."
            ui_confirm "Install it here and update the server list?" || return 1
            list_current_or_cancel || return 1
            PLACE_AFTER=true ;;
        running | partial | stopped)
            ui_warning "$name is installed on $where ($state), where the server list has it."
            pick "What now?" \
                "Cancel — to move it with its data, use \"Migrate a stack to another server\" in $where's menu" \
                "Install a separate copy here — the list keeps pointing to $where, so updates here skip this copy and other stacks use the one on $where" \
                || return 1
            if [ "$PICK" -eq 0 ]; then
                echo "  To move $name with its data, use \"Migrate a stack to another server\" in $where's menu."
                return 1
            fi ;;
        *)
            ui_warning "The server list has $name on $where, but that couldn't be checked ($where didn't answer, or can't tell)."
            echo "  The list isn't changed. Later, ./scripts/servers.sh fix shows and corrects what differs."
            ui_confirm "Install anyway?" || return 1 ;;
    esac
}

# After a successful install: place the stack on this server in the list.
place_stack_here() {
    local stack="$1" rc=0
    echo
    run_guarded save_placements "$stack=$THIS_SERVER" || rc=$?
    # Ctrl+C can come after the list was saved: go by what the list says now.
    load_config 2>/dev/null || true
    if [ "${STACK_SERVER[$stack]:-}" = "$THIS_SERVER" ]; then
        ui_success "The server list now has ${STACK_NAMES[$stack]} on $THIS_SERVER."
    else
        ui_warning "${STACK_NAMES[$stack]} is installed, but the server list wasn't updated."
        echo "  Run ./scripts/servers.sh fix to update it."
    fi
}

# Ask before installing what would exceed this server's capacity.
confirm_over_capacity() {
    local stack
    local -a bad=()
    for stack in "$@"; do
        [ "${REC_VERDICT[$stack]}" = over ] && bad+=("$stack")
    done
    [ ${#bad[@]} -gt 0 ] || return 0
    echo
    ui_warning "Over this server's capacity:"
    for stack in "${bad[@]}"; do echo "      ${STACK_NAMES[$stack]}: ${REC_REASON[$stack]}"; done
    ui_confirm "Install anyway?"
}

# One bar of <width> cells split into segments: "<char> <color> <value>"
# triples. A segment with a value gets at least one cell; the last takes the rest.
_capacity_bar() {
    local width="$1"; shift
    local -a ch=() col=() val=()
    local total=0 i used=0 cells out=""
    while [ $# -ge 3 ]; do ch+=("$1"); col+=("$2"); val+=("$3"); total=$((total + $3)); shift 3; done
    [ "$total" -gt 0 ] || total=1
    for (( i=0; i<${#val[@]}; i++ )); do
        if [ "$i" -eq $(( ${#val[@]} - 1 )) ]; then
            cells=$((width - used))
        else
            cells=$(( (val[i] * width + total / 2) / total ))
            [ "${val[$i]}" -le 0 ] || [ "$cells" -ge 1 ] || cells=1
        fi
        [ "$cells" -ge 0 ] || cells=0
        used=$((used + cells))
        out+="${col[$i]}$(printf '%*s' "$cells" '' | sed "s/ /${ch[$i]}/g")${NC}"
    done
    echo -e "$out"
}

# What this server has for new stacks and what the lab already takes, as a bar
# each for RAM and disk. After recommend_stacks. The other servers' room is in
# Set up multi-server mode, which scans them.
show_server_capacity() {
    local stack ram_used=0 disk_used=0 total free held over="" width=40
    local disk_free disk_keep disk_avail
    for stack in "${STACK_ORDER[@]}"; do
        if [ "${REC_HERE[$stack]:-${REC_VERDICT[$stack]:-}}" = installed ]; then
            ram_used=$((ram_used + $(_rec_ram "$stack")))
            disk_used=$((disk_used + ${STACK_DISK_GB[$stack]:-0}))
        fi
    done
    total=$(server_profile_get ram_total_mb "$AI_ENGINEERING_LAB_PROFILE" 2>/dev/null || echo 0)
    [[ "$total" =~ ^[0-9]+$ ]] || total=0
    [ "$total" -ge "$REC_BUDGET_MB" ] || total=$REC_BUDGET_MB
    free=$((REC_BUDGET_MB > ram_used ? REC_BUDGET_MB - ram_used : 0))
    [ "$ram_used" -le "$REC_BUDGET_MB" ] || over="  ${RED}over by $(_gb $((ram_used - REC_BUDGET_MB))) GB${NC}"
    held=$((total - free - (ram_used < REC_BUDGET_MB ? ram_used : REC_BUDGET_MB)))
    local lab_now now=""
    lab_now=$(server_profile_get ram_lab_mb "$AI_ENGINEERING_LAB_PROFILE" 2>/dev/null || echo "")
    [[ "$lab_now" =~ ^[0-9]+$ ]] && [ "$lab_now" -gt 0 ] && now="$(_gb "$lab_now") GB in use right now"
    echo
    echo -e "  ${BOLD}This server: room for new stacks${NC}"
    echo
    echo -e "  ${BOLD}RAM${NC}   ${DIM}$(_gb "$total") GB in the machine${NC}"
    echo -e "        $(_capacity_bar "$width" '█' "$BLUE" "$((ram_used < REC_BUDGET_MB ? ram_used : REC_BUDGET_MB))" '█' "$GREEN" "$free" '░' "$DIM" "$held")"
    _capacity_row "$BLUE" '█' "Installed stacks" "$(_gb "$ram_used") GB" "${now}${over}"
    _capacity_row "$GREEN" '█' "Free for new stacks" "$(_gb "$free") GB" ""
    _capacity_row "$DIM" '░' "Held back" "$(_gb "$held") GB" "for the system and a safety margin"

    disk_free=$(server_profile_get disk_free_storage_gb "$AI_ENGINEERING_LAB_PROFILE" 2>/dev/null || echo "")
    if [[ "$disk_free" =~ ^[0-9]+$ ]]; then
        disk_keep=$REC_DISK_RESERVE_GB
        [ "$disk_free" -ge "$disk_keep" ] || disk_keep=$disk_free
        disk_avail=$((disk_free - disk_keep))
        echo
        echo -e "  ${BOLD}Disk${NC}  ${DIM}$((disk_used + disk_free)) GB for containers${NC}"
        echo -e "        $(_capacity_bar "$width" '█' "$BLUE" "$disk_used" '█' "$GREEN" "$disk_avail" '░' "$DIM" "$disk_keep")"
        _capacity_row "$BLUE" '█' "Installed stacks" "${disk_used} GB" ""
        _capacity_row "$GREEN" '█' "Free for new stacks" "${disk_avail} GB" ""
        _capacity_row "$DIM" '░' "Kept free" "${disk_keep} GB" "so the disk never fills up"
    fi
    echo
}

# One legend row under a bar: a colored block, a label, a value and a note.
_capacity_row() {  # _capacity_row <color> <char> <label> <value> <note>
    echo -e "        ${1}${2}${NC} $(printf '%-22s %9s' "$3" "$4")${5:+   ${DIM}$5${NC}}"
}

# The stacks this server can't run, one line each with why and what it has.
# After recommend_stacks.
show_unsupported() {
    local stack n=0 line
    for stack in "${STACK_ORDER[@]}"; do
        [ "${REC_HERE[$stack]:-${REC_VERDICT[$stack]:-}}" = unsupported ] || continue
        is_local_stack "$stack" || continue
        [ "$n" -gt 0 ] || { echo -e "  ${BOLD}Can't run on this server${NC}"; }
        n=$((n + 1))
        line="${REC_HERE_WHY[$stack]:-${REC_REASON[$stack]:-}}"
        echo -e "    ${RED}✗${NC} ${STACK_NAMES[$stack]}  ${DIM}${line}${NC}"
    done
    [ "$n" -eq 0 ] || echo
}

# Ask the other servers which stacks they have installed (the "installed on"
# column of the capacity labels) and say which didn't answer.
show_remote_installs() {
    echo -e "  ${DIM}Asking the other servers what they have installed...${NC}"
    probe_other_stacks
    echo -e "  ${DIM}Installed on: stacks another server already runs; nothing is shown for the rest.${NC}"
    [ -z "$REMOTE_UNREACHABLE" ] || echo -e "  ${YELLOW}!${NC} No answer from ${REMOTE_UNREACHABLE}: what it has installed isn't shown."
}

install_stack_menu() {
    prepare_install_runtime || return 0
    load_config 2>/dev/null || true
    refresh_states --no-sudo
    local -a labels=() cands=()
    local stack recommended=false multi=false
    multi_server_menu && multi=true
    if load_recommendations; then
        recommended=true
        echo
        if [ "$multi" = true ]; then
            show_server_capacity
            show_unsupported
            echo -e "  ${DIM}Fits: it fits in the RAM this server has left. Over capacity: installing it would exceed what it can run.${NC}"
            show_remote_installs
            echo
            mapfile -t cands < <(rec_capacity_candidates)
            for stack in "${cands[@]}"; do
                labels+=("$(rec_label "$stack")  $(rec_capacity_label "$stack")")
            done
        else
            show_server_capacity
            rec_overview
            echo
            mapfile -t cands < <(rec_selectable)
            for stack in "${cands[@]}"; do
                labels+=("$(rec_label "$stack")  $(rec_group_short "$stack")")
            done
        fi
        if [ ${#cands[@]} -eq 0 ]; then
            ui_warning "No stack is supported on this server (see above)."
            return 0
        fi
    else
        cands=("${STACK_ORDER[@]}")
        for stack in "${cands[@]}"; do labels+=("$(stack_label "$stack")"); done
    fi
    pick "Install which stack?" "${labels[@]}" || return 0
    stack="${cands[$PICK]}"
    PLACE_AFTER=false
    if [ "$multi" = true ]; then
        confirm_placement "$stack" || { echo "  Cancelled."; return 0; }
    fi
    if [ "$recommended" = true ] && [ "$multi" = true ]; then
        confirm_capacity "$stack" || { echo "  Cancelled."; return 0; }
    elif [ "$recommended" = true ]; then
        confirm_over_capacity "$stack" || { echo "  Cancelled."; return 0; }
    fi
    echo
    if [ "$multi" = true ]; then
        # Only this installer: the list is already handled here.
        AI_ENGINEERING_LAB_PLACEMENT_HANDLED=1 run_step "$SCRIPT_DIR/${STACK_SCRIPTS[$stack]}"
    else
        run_step "$SCRIPT_DIR/${STACK_SCRIPTS[$stack]}"
    fi
    # The list changes only once the installer has succeeded.
    if [ "$PLACE_AFTER" = true ] && [ "$STEP_RC" -eq 0 ]; then
        place_stack_here "$stack"
    fi
}

install_all() {
    prepare_install_runtime || return 0
    load_config 2>/dev/null || true
    refresh_states --no-sudo
    local stack recommended=false
    local -a ordered=() cands=() labels=() preidx=()
    local multi=false
    multi_server_menu && multi=true
    load_recommendations && recommended=true
    if [ "$recommended" = true ] && [ "$multi" = true ]; then
        # Same labels as "Install a stack": Fits / Over capacity / Installed,
        # for the stacks the server list assigns to this server.
        mapfile -t ordered < <(rec_capacity_candidates)
    elif [ "$recommended" = true ]; then
        mapfile -t ordered < <(rec_selectable local)
    else
        ordered=("${STACK_ORDER[@]}")
    fi
    for stack in "${ordered[@]}"; do
        is_local_stack "$stack" || continue
        stack_external "$stack" && continue
        cands+=("$stack")
        if [ "$recommended" = true ] && [ "$multi" = true ]; then
            labels+=("$(rec_label "$stack")  $(rec_capacity_label "$stack")")
        elif [ "$recommended" = true ]; then
            labels+=("$(rec_label "$stack")  $(rec_group_short "$stack")")
        else
            labels+=("$(printf '%-34s %5s MB%s' "${STACK_NAMES[$stack]}" \
                "${STACK_RAM_MB[$stack]}" "$(stack_installed "$stack" && echo '  [installed]')")")
        fi
    done

    local host_mb
    host_mb=$(host_ram_mb)
    echo
    if [ "$recommended" = true ]; then
        if [ "$multi" = true ]; then
            local n_else=0
            show_server_capacity
            for stack in "${STACK_ORDER[@]}"; do
                is_local_stack "$stack" || n_else=$((n_else + 1))
            done
            show_unsupported
            [ "$n_else" -eq 0 ] || echo -e "  ${DIM}${n_else} stacks are assigned to other servers and aren't listed (Set up multi-server mode changes that).${NC}"
            echo -e "  ${DIM}Fits: it fits in the RAM this server has left. Over capacity: installing it would exceed what it can run.${NC}"
            show_remote_installs
        else
            show_server_capacity
            rec_overview local
        fi
    fi
    if [ ${#cands[@]} -eq 0 ]; then
        ui_warning "Nothing to install here: no supported stack is assigned to this server."
        return 0
    fi
    pick_many "Install which stacks?" "${preidx[*]:-}" "${labels[@]}" || return 0
    if [ ${#PICKED[@]} -eq 0 ]; then
        echo "  Nothing selected."
        return 0
    fi
    local -a chosen=() todo=()
    local i dep
    for i in "${PICKED[@]}"; do chosen+=("${cands[$i]}"); done

    # What the selection needs and isn't installed yet joins it, in order.
    local -a added=()
    while read -r dep; do
        [ -n "$dep" ] || continue
        if stack_installed "$dep" || stack_external "$dep"; then continue; fi
        if ! is_local_stack "$dep"; then
            ui_warning "${STACK_NAMES[$dep]} is needed but is assigned to another server: install it there."
            continue
        fi
        added+=("$dep")
    done < <(stack_deps_missing "${chosen[@]}")
    chosen+=("${added[@]}")
    if [ ${#added[@]} -gt 0 ]; then
        echo -e "  ${YELLOW}!${NC} Also installing what these need:"
        for dep in "${added[@]}"; do echo "      + ${STACK_NAMES[$dep]}"; done
    fi
    # Without what runs on another server or is provided externally.
    for dep in $(stack_deps_resolved "${chosen[@]}"); do
        if is_local_stack "$dep" && ! stack_external "$dep"; then todo+=("$dep"); fi
    done

    # RAM: what is selected plus what already runs here, against the host.
    local -A counted=()
    local total=0
    for stack in "${todo[@]}"; do counted[$stack]=1; done
    for stack in "${STACK_ORDER[@]}"; do
        if [ -z "${counted[$stack]:-}" ] && stack_installed "$stack"; then counted[$stack]=1; fi
    done
    if [ "$recommended" = true ]; then
        total=$(rec_ram_total "${!counted[@]}")
    else
        total=$(stacks_ram_total "${!counted[@]}")
    fi

    echo
    echo -e "  ${BOLD}These stacks will be installed on this server, in this order:${NC}"
    for stack in "${todo[@]}"; do
        echo "    • ${STACK_NAMES[$stack]}  ${DIM}(about $([ "$recommended" = true ] && _rec_ram "$stack" || echo "${STACK_RAM_MB[$stack]}") MB)${NC}"
    done
    echo
    if [ "$recommended" = true ]; then
        echo "  Estimated RAM with what is already installed: $total MB of the $REC_BUDGET_MB MB budget"
        confirm_over_capacity "${todo[@]}" || { echo "  Cancelled."; return 0; }
    elif [ "$host_mb" -gt 0 ]; then
        local pct=$(( total * 100 / host_mb ))
        echo "  Estimated RAM with what is already installed: $(( total / 1024 )) GB of $(( host_mb / 1024 )) GB (${pct}%)"
        if [ "$pct" -gt "$REC_BUDGET_PCT" ]; then
            ui_warning "That is above ${REC_BUDGET_PCT}% of this server's RAM. It can still work, but expect swapping; drop a stack to be safe."
        fi
    fi
    echo
    ui_confirm "Install ${#todo[@]} stacks?" || { echo "  Cancelled."; return 0; }

    local -a failed=()
    local rc
    trap 'true' INT
    for stack in "${todo[@]}"; do
        echo
        ui_section "── ${STACK_NAMES[$stack]} ──"
        rc=0
        "$SCRIPT_DIR/${STACK_SCRIPTS[$stack]}" || rc=$?
        [ "$rc" -eq 130 ] && { failed+=("${STACK_NAMES[$stack]} (cancelled)"); break; }
        [ "$rc" -ne 0 ] && failed+=("${STACK_NAMES[$stack]}")
    done
    default_int_trap

    echo
    if [ ${#failed[@]} -eq 0 ]; then
        ui_success "${#todo[@]} stacks installed."
    else
        ui_error "Some stacks did not install: ${failed[*]}"
        echo -e "    ${DIM}Scroll up for the errors, fix them, then install those stacks again.${NC}"
    fi
}

# For screens that list installed stacks or services: when states can't be
# read, say why instead of claiming nothing is installed.
states_or_explain() {
    [ "$STATES_KNOWN" = true ] && return 0
    ui_warning "Can't read service states: ${STATES_REASON}."
    return 1
}

remove_stack_menu() {
    states_or_explain || return 0
    local -a labels=() keys=()
    local stack
    for stack in "${STACK_ORDER[@]}"; do
        if stack_installed "$stack"; then
            labels+=("${STACK_NAMES[$stack]}")
            keys+=("$stack")
        fi
    done
    if [ ${#keys[@]} -eq 0 ]; then
        ui_warning "No stacks are installed."
        return 0
    fi

    pick "Remove which stack?" "${labels[@]}" || return 0
    local key="${keys[$PICK]}" name="${labels[$PICK]}"

    pick "How should ${name} be removed?" \
        "Keep data — stop it and remove its containers; volumes and images stay" \
        "Delete everything — also delete its volumes and images $DESTRUCTIVE_TAG" || return 0
    echo
    if [ "$PICK" -eq 0 ]; then
        ui_confirm "Remove ${name}? Its data is kept." || { echo "  Cancelled."; return 0; }
        run_step remove_stack_keep_data "$key"
    else
        # destroy_stack shows what will be deleted and asks before deleting.
        run_step destroy_stack "$key"
        # Fully removed with its data: off the server list too.
        if [ "$STEP_RC" -eq 0 ]; then run_guarded drop_placements_here "$key" || true; fi
    fi
}

restart_menu() {
    states_or_explain || return 0
    local -a names=() units=()
    local svc
    while IFS= read -r svc; do
        if [ -n "${SVC_STATE[$svc]:-}" ]; then
            names+=("$(service_display_name "$svc")")
            units+=("$svc")
        fi
    done < <(all_service_units)
    if [ ${#names[@]} -eq 0 ]; then
        ui_warning "No services are installed."
        return 0
    fi

    pick "Restart which service?" "${names[@]}" "All services" || return 0
    local -a targets
    if [ "$PICK" -eq ${#names[@]} ]; then
        targets=("${!units[@]}")
    else
        targets=("$PICK")
    fi

    echo
    local i errors=0
    for i in "${targets[@]}"; do
        if service_ctl restart "${units[$i]}" &>/dev/null; then
            ui_success "${names[$i]} restarted"
        else
            ui_error "${names[$i]} failed to restart — check \"View service logs\""
            errors=$((errors + 1))
        fi
    done
    return "$errors"
}

show_service_urls() {
    states_or_explain || return 0
    ui_section "Service URLs"
    echo

    printf "  ${DIM}  %-16s  %s${NC}\n" "SERVICE" "URL"

    local found=0 stack svc
    local -a svcs
    for stack in "${STACK_ORDER[@]}"; do
        stack_installed "$stack" || continue
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do
            local port proto name url
            port=$(service_port "$svc")
            proto=$(service_protocol "$svc")
            if [ -z "$port" ] || [ "$proto" = "none" ]; then continue; fi
            name=$(service_display_name "$svc")
            if [ "$proto" = "http" ]; then url="http://$(probe_host):${port}"; else url="$(probe_host):${port}"; fi
            printf "  %b %-16s  %s\n" "$(state_icon "$svc")" "$name" "$url"
            found=$((found + 1))
        done
    done

    if [ "$found" -eq 0 ]; then
        ui_warning "No installed service has a web or network address."
    fi
    echo
    if publishes_everywhere; then
        local ip_hint="this server's IP"
        [ -n "$_IP" ] && ip_hint="$_IP"
        echo -e "  ${DIM}From another machine, replace 'localhost' with ${ip_hint}.${NC}"
    fi
    access_hint
}

show_resource_usage() {
    ui_section "Resource usage"
    echo
    local disk_used disk_avail disk_pct mem_total mem_used
    read -r disk_used disk_avail disk_pct < <(df -h / 2>/dev/null | awk 'NR==2{print $3, $4, $5}') || true
    read -r mem_total mem_used < <(free -h 2>/dev/null | awk '/Mem:/{print $2, $3}') || true

    local df_out images_size="" volumes_size=""
    df_out=$(engine system df 2>/dev/null || true)
    if [ -n "$df_out" ]; then
        images_size=$(awk '/^Images/{print $4}' <<< "$df_out")
        # "Local Volumes" is two words, so SIZE is field 5.
        volumes_size=$(awk '/^Local Volumes/{print $5}' <<< "$df_out")
    fi

    printf "  ${DIM}%-20s  %-14s  %s${NC}\n" "RESOURCE" "USED" "TOTAL / FREE"
    printf "  %-20s  %-14s  %s free\n" "Disk (/)" "${disk_used:-?} (${disk_pct:-?})" "${disk_avail:-?}"
    printf "  %-20s  %-14s  %s total\n" "Memory" "${mem_used:-?}" "${mem_total:-?}"
    [ -n "$images_size" ] && printf "  %-20s  %s\n" "Container images" "$images_size"
    [ -n "$volumes_size" ] && printf "  %-20s  %s\n" "Volumes" "$volumes_size"

    # Per-volume sizes from one `system df -v` (works for Podman and both
    # Docker modes; volume mountpoints aren't readable under rootful Docker).
    echo
    ui_section "Volumes by stack"
    local -A vol_size=()
    local name size
    while read -r name size; do
        [ -n "$name" ] && vol_size["$name"]="$size"
    done < <(engine system df -v 2>/dev/null | awk '
        /^Local Volumes space usage/ {section=1; next}
        section && /^VOLUME NAME/ {rows=1; next}
        rows && NF==0 {exit}
        rows {print $1, $NF}' || true)

    local stack vol any=false
    local -a vols
    for stack in "${STACK_ORDER[@]}"; do
        stack_installed "$stack" || continue
        IFS=',' read -ra vols <<< "${STACK_VOLUMES[$stack]}"
        local list=""
        for vol in "${vols[@]}"; do
            [ -n "${vol_size[$vol]:-}" ] && list+="${vol} (${vol_size[$vol]}), "
        done
        if [ -n "$list" ]; then
            any=true
            printf "  %-20s  %s\n" "${STACK_NAMES[$stack]}" "${list%, }"
        fi
    done
    [ "$any" = true ] || echo -e "  ${DIM}No volumes found.${NC}"
}

view_service_logs() {
    states_or_explain || return 0
    local -a names=() units=()
    local svc
    while IFS= read -r svc; do
        if [ -n "${SVC_STATE[$svc]:-}" ]; then
            names+=("$(service_display_name "$svc")")
            units+=("$svc")
        fi
    done < <(all_service_units)
    if [ ${#names[@]} -eq 0 ]; then
        ui_warning "No services are installed."
        return 0
    fi

    pick "View logs for which service?" "${names[@]}" || return 0
    local unit="${units[$PICK]}"

    echo
    echo -e "  ${DIM}Last 50 lines of ${names[$PICK]}:${NC}"
    echo -e "  ${DIM}──────────────────────────────────────────────────${NC}"
    if is_docker; then
        engine logs --tail 50 "$(svc_container "$unit")" 2>&1 || ui_warning "No logs available"
    else
        journalctl --user -u "$unit" -n 50 --no-pager 2>/dev/null || ui_warning "No logs available"
    fi
    echo -e "  ${DIM}──────────────────────────────────────────────────${NC}"
    echo
    if ui_confirm "Follow new log lines live? (Ctrl+C stops)"; then
        trap 'true' INT
        if is_docker; then
            engine logs -f --tail 0 "$(svc_container "$unit")" 2>&1 || true
        else
            journalctl --user -u "$unit" -f 2>/dev/null || true
        fi
        default_int_trap
    fi
}

edit_env() {
    if [ ! -f "$AI_ENGINEERING_LAB_ENV_FILE" ]; then
        echo "  No settings file yet. Creating it from the template..."
        mkdir -p "$(dirname "$AI_ENGINEERING_LAB_ENV_FILE")"
        cp "$PROJECT_DIR/.env.example" "$AI_ENGINEERING_LAB_ENV_FILE"
        chmod 600 "$AI_ENGINEERING_LAB_ENV_FILE"
        ui_success "Created $AI_ENGINEERING_LAB_ENV_FILE"
        echo -e "  ${DIM}Replace every changeme_* password before installing stacks.${NC}"
        echo
    fi

    local editor="${VISUAL:-${EDITOR:-}}"
    if [ -z "$editor" ]; then
        local e
        for e in nano vim vi; do
            command -v "$e" &>/dev/null && { editor="$e"; break; }
        done
    fi
    if [ -z "$editor" ]; then
        ui_error "No text editor found. Set \$EDITOR, or edit $AI_ENGINEERING_LAB_ENV_FILE by hand."
        return 1
    fi
    echo -e "  ${DIM}Opening $AI_ENGINEERING_LAB_ENV_FILE in $editor...${NC}"
    # $editor may include arguments (e.g. "code --wait").
    # shellcheck disable=SC2086
    $editor "$AI_ENGINEERING_LAB_ENV_FILE"
    echo
    echo -e "  ${DIM}Running stacks pick up changes after a restart (\"Restart a service\").${NC}"
}

# Container runtime → Set up runtime (shown only before a runtime is chosen).
rt_setup_menu() {
    if runtime_chosen; then
        ui_warning "$(runtime_label) is already the active runtime."
        return 0
    fi
    choose_project_runtime || return 0
}

# Container runtime → Install Podman / Install Docker (the one not installed
# yet, after setup). It's installed alongside; the active runtime stays.
rt_install_menu() {
    local rt="$1" mode=""
    if runtime_installed "$rt"; then
        ui_success "$(runtime_label_of "$rt") is already installed."
        return 0
    fi
    echo "  $(runtime_name "$rt") is installed alongside $(runtime_name "$AI_ENGINEERING_LAB_RUNTIME"), which stays the active runtime."
    echo -e "  ${DIM}Afterwards, \"Switch active runtime\" moves the stacks to it.${NC}"
    echo
    if [ "$rt" = docker ]; then
        pick "Install Docker how?" \
            "Rootful — Docker's standard system daemon" \
            "Rootless — a per-user Docker daemon, like Podman" || return 0
        mode=rootful; [ "$PICK" -eq 1 ] && mode=rootless
    else
        ui_confirm "Install Podman?" "Yes" || return 0
    fi
    echo
    run_runtime_setup "$rt" "$mode" || true
}

# Container runtime → Switch active runtime (both installed).
# switch-runtime.sh rolls back on its own if it fails or gets Ctrl+C.
rt_switch_menu() {
    local rc=0
    "$SCRIPT_DIR/switch-runtime.sh" "$@" || rc=$?
    reload_runtime_config
    refresh_states
    return "$rc"
}

# Container runtime → Roll back unfinished switch.
rt_rollback_menu() { rt_switch_menu --rollback; }

# Container runtime → Make <other> active (the active runtime isn't installed).
rt_activate_menu() { rt_switch_menu --activate "$(other_runtime)"; }

# Container runtime → Update runtime packages. With both installed, ask which.
rt_update_menu() {
    local -a args=()
    if runtime_installed podman && runtime_installed docker; then
        local -a rts=("$AI_ENGINEERING_LAB_RUNTIME" "$(other_runtime)")
        pick "Update which runtime?" "$(runtime_label_of "${rts[0]}") — active" "$(runtime_label_of "${rts[1]}") — not active" || return 0
        args=(--runtime "${rts[$PICK]}")
        echo
    fi
    "$SCRIPT_DIR/update-runtime.sh" "${args[@]}"
}

# Container runtime → Check / repair runtime (the active runtime only)
rt_check_menu() {
    if ! runtime_chosen; then
        ui_warning "No runtime is set up yet. Choose \"Set up runtime\"."
        return 0
    fi
    echo -e "  Runtime: ${BOLD}$(runtime_label)${NC}"
    echo
    check_prerequisites || true
    echo
    if ui_confirm "Run the $(runtime_name "$AI_ENGINEERING_LAB_RUNTIME") setup script to repair it?"; then
        run_runtime_setup "$AI_ENGINEERING_LAB_RUNTIME" "$( is_docker && echo "$DOCKER_MODE" )"
    fi
}

# Runtimes "Remove runtime" can act on: installed ones, plus one whose
# earlier removal hasn't finished (packages may already be gone), so running
# it again can finish the job.
removable_runtimes() {
    runtime_chosen || return 0
    local rt
    for rt in podman docker; do
        if runtime_installed "$rt" || removal_pending_for "$rt"; then echo "$rt"; fi
    done
}
runtime_removable() { [ -n "$(removable_runtimes)" ] && ! switch_pending; }

# Remove runtime (Container runtime, and the last step of Uninstall / Reset):
# completely uninstall Podman or Docker. With both installed it asks which.
# The active runtime can't go while stacks are installed on it; the inactive
# one takes the stacks a switch left stopped there with it. uninstall-runtime.sh
# shows the dry-run summary and asks for the runtime's name before it changes
# anything; it clears RUNTIME= (active runtime only) once verification passes.
# Then, if the other runtime is installed, this offers to make it active.
rt_remove_menu() {
    if ! runtime_chosen; then
        ui_warning "No runtime is set up for this project, so there's nothing to remove."
        return 0
    fi
    if switch_pending; then
        ui_error "A runtime switch didn't finish. Roll it back first (Container runtime → Roll back unfinished switch)."
        return 0
    fi
    local -a rts labels=()
    mapfile -t rts < <(removable_runtimes)
    [ ${#rts[@]} -gt 0 ] || { ui_warning "No runtime is installed, so there's nothing to remove."; return 0; }
    local rt="${rts[0]}" r
    if [ ${#rts[@]} -gt 1 ]; then
        for r in "${rts[@]}"; do
            if [ "$r" = "$AI_ENGINEERING_LAB_RUNTIME" ]; then labels+=("$(runtime_label_of "$r") — the active runtime")
            else labels+=("$(runtime_label_of "$r") — installed, not active"); fi
        done
        pick "Remove which runtime?" "${labels[@]}" || return 0
        rt="${rts[$PICK]}"
        echo
    fi

    local name stack in_use=""
    name=$(runtime_name "$rt")
    if [ "$rt" = "$AI_ENGINEERING_LAB_RUNTIME" ]; then
        refresh_states
        if [ "$STATES_KNOWN" = true ]; then
            for stack in "${STACK_ORDER[@]}"; do
                stack_installed "$stack" && in_use+="${STACK_NAMES[$stack]}, "
            done
        fi
        # (When states can't be read, the script's own check decides.)
        if [ -n "$in_use" ]; then
            ui_error "${name} can't be removed while stacks use it: ${in_use%, }."
            if runtime_installed "$(other_runtime)"; then
                echo "    Switch them to $(runtime_name "$(other_runtime)") first (Switch active runtime), or remove them with Uninstall / Reset."
            else
                echo "    Remove them first with Uninstall / Reset (back up anything you want to keep)."
            fi
            echo
            ui_confirm "Open Uninstall / Reset now?" "No" && uninstall_menu
            return 0
        fi
    fi
    run_step "$SCRIPT_DIR/uninstall-runtime.sh" --runtime "$rt"
    reload_runtime_config
    if ! runtime_chosen; then
        # The active runtime is gone. If the other one is installed, offer it.
        local other
        other=$(other_runtime "$rt")
        if runtime_installed "$other"; then
            echo
            if ui_confirm "Make $(runtime_label_of "$other") the active runtime?" "Yes"; then
                run_step "$SCRIPT_DIR/switch-runtime.sh" --activate "$other"
            else
                echo -e "  ${DIM}No active runtime now; \"Set up runtime\" picks one.${NC}"
            fi
        fi
        # Restart so the header and menu start over.
        ui_pause
        exec "$PROJECT_DIR/ai-engineering-lab.sh"
    fi
}

# Preview first by default: the dry run lists exactly what a reset would
# remove (queried live) and changes nothing.
uninstall_menu() {
    local -a opts=(
        "Preview — list everything that would be removed (dry run, changes nothing)"
        "Uninstall / Reset — remove it all $DESTRUCTIVE_TAG"
        "Start fresh — preview (dry run, changes nothing)"
        "Start fresh — remove the stacks and images, then install the same stacks again $DESTRUCTIVE_TAG"
    ) keys=(preview reset fresh_preview fresh)
    # Stacks dropped from the project leave their deployed files behind.
    if [ -n "$(leftover_definitions)" ]; then
        opts+=("Remove leftovers — of stacks this project no longer has (asks before each volume)")
        keys+=(leftovers)
    fi
    if runtime_removable; then
        opts+=("Remove runtime — uninstall Podman or Docker completely $DESTRUCTIVE_TAG")
        keys+=(runtime)
    fi
    pick "Uninstall / Reset" "${opts[@]}" || return 0
    echo
    case "${keys[$PICK]}" in
        preview) run_step "$SCRIPT_DIR/reset.sh" --dry-run ;;
        reset) confirm_then "This removes everything the lab created on this server. Continue?" "$SCRIPT_DIR/reset.sh" ;;
        fresh_preview) run_step "$SCRIPT_DIR/start-fresh.sh" --dry-run ;;
        fresh) run_step "$SCRIPT_DIR/start-fresh.sh" ;;
        leftovers) run_step "$SCRIPT_DIR/reset.sh" --leftovers ;;
        runtime) rt_remove_menu ;;
    esac
}

# Destructive sub-scripts ask their own detailed questions; this extra
# confirmation makes sure nobody gets there by a slip of the arrow key.
confirm_then() {
    local question="$1"; shift
    if ui_confirm "$question"; then
        echo
        run_step "$@"
    else
        echo "  Cancelled."
    fi
}

# ──────────────────────────────────────────────────────────────
# Backup settings & schedule
# ──────────────────────────────────────────────────────────────

# What a backup run is set to do, as the menu shows it.
backup_show_settings() {
    local dest keep stacks state pg sched remote last
    dest=$(backup_dest)
    keep=$(backup_setting MAX_BACKUPS)
    stacks=$(backup_setting BACKUP_STACKS); stacks="${stacks:-all}"
    state=$(backup_setting BACKUP_STATE)
    pg=$(backup_setting BACKUP_PG_DUMP)
    remote=$(backup_setting BACKUP_REMOTE); remote="${remote:-not set (backups stay on this server)}"
    if backup_schedule_installed; then
        sched="on — $(backup_setting BACKUP_DAYS) at $(backup_setting BACKUP_TIMES)"
    else
        sched="off"
    fi
    last=$(backup_last_summary); last="${last#*|}"
    ui_section "Backup settings"
    printf "  %-18s %s\n" "Destination" "$dest"
    printf "  %-18s %s\n" "Keep" "the newest $keep"
    printf "  %-18s %s\n" "Stacks (scheduled)" "$stacks"
    printf "  %-18s %s\n" "Settings and state" "$state"
    printf "  %-18s %s\n" "PostgreSQL dump" "$pg"
    printf "  %-18s %s\n" "Schedule" "$sched"
    printf "  %-18s %s\n" "Off-site copy" "$remote"
    [ -z "$last" ] || printf "  %-18s %s\n" "Last result" "$last"
}

# Ask for a new value of <key>; an empty answer brings the default back.
backup_edit_value() {
    local key="$1" prompt="$2" cur val
    if [ "$key" = BACKUP_DEST ]; then cur=$(backup_dest); else cur=$(backup_setting "$key"); fi
    val=$(ui_input "$prompt" "$cur") || return 0
    if [ "$val" = "$cur" ]; then
        echo "  Unchanged."
        return 0
    fi
    if backup_set "$key" "$val"; then
        ui_success "Saved"
        case "$key" in BACKUP_DAYS|BACKUP_TIMES) backup_apply_schedule ;; esac
    fi
}

# yes ↔ no.
backup_toggle() {
    local key="$1" cur
    cur=$(backup_setting "$key")
    if [ "$cur" = yes ]; then backup_set "$key" no; else backup_set "$key" yes; fi
    ui_success "$key is now $(backup_setting "$key")"
}

# After the days or times changed, rewrite the timer if it's on.
backup_apply_schedule() {
    backup_schedule_installed || return 0
    "$SCRIPT_DIR/backup-schedule.sh" apply
}

backup_pick_days() {
    pick "Run the backup on which days?" \
        "Every day" \
        "Weekdays (Mon–Fri)" \
        "Weekends (Sat, Sun)" \
        "Choose the days…" || return 0
    local days
    case "$PICK" in
        0) days=daily ;;
        1) days=Mon,Tue,Wed,Thu,Fri ;;
        2) days=Sat,Sun ;;
        3) days=$(ui_input "Days (Mon,Tue,Wed,Thu,Fri,Sat,Sun — comma-separated)" "$(backup_setting BACKUP_DAYS)") || return 0 ;;
    esac
    if backup_set BACKUP_DAYS "$days"; then
        ui_success "Saved"
        backup_apply_schedule
    fi
}

backup_pick_stacks() {
    local cur val stack_keys="${STACK_ORDER[*]}"
    cur=$(backup_setting BACKUP_STACKS); cur="${cur:-all}"
    echo -e "  ${DIM}Stacks: ${stack_keys}${NC}"
    val=$(ui_input "Stacks to back up on a schedule (comma-separated, or all)" "$cur") || return 0
    [ "$val" != all ] || val=""
    if backup_set BACKUP_STACKS "$val"; then ui_success "Saved"; fi
}

# Off-site copy: where it goes, SSH access, a test and a manual send.
backup_remote_menu() {
    local remote host
    while true; do
        remote=$(backup_setting BACKUP_REMOTE)
        echo
        ui_section "Off-site copy"
        echo "  Each backup is copied to another machine with rsync over SSH, so losing this"
        echo "  server (or its disk) doesn't lose the backups. The remote keeps the same number."
        echo -e "  Now: ${remote:-not set}"
        pick "Off-site copy" \
            "Set the destination (user@host:/path)" \
            "Set up SSH access — make a key and copy it to the remote" \
            "Test the connection" \
            "Send the newest backup now" \
            "Turn the off-site copy off" || return 0
        echo
        case "$PICK" in
            0) backup_edit_value BACKUP_REMOTE "Remote (user@host:/path)" ;;
            1)
                if [ -z "$remote" ]; then ui_warning "Set the destination first."; continue; fi
                host="${remote%%:*}"
                ensure_ssh_key || continue
                echo "  Copying your key to $host (it asks for that account's password once)..."
                ssh-copy-id "$host" || ui_error "ssh-copy-id failed — see above."
                ui_pause ;;
            2) run_step "$SCRIPT_DIR/backup.sh" --test-remote; ui_pause ;;
            3) run_step "$SCRIPT_DIR/backup.sh" --push; ui_pause ;;
            4)
                backup_unset BACKUP_REMOTE
                ui_success "The off-site copy is off (nothing on the remote was deleted)" ;;
        esac
    done
}

backup_settings_menu() {
    local -a opts keys
    local sched_label
    while true; do
        echo
        backup_show_settings
        if backup_schedule_installed; then sched_label="Schedule — turn off"; else sched_label="Schedule — turn on"; fi
        opts=(
            "Back up now"
            "Destination — where backups are saved"
            "Keep — how many backups to keep"
            "Stacks — which stacks a scheduled backup covers"
            "Settings and state — include .env, server list and image pins (yes/no)"
            "PostgreSQL dump — include a SQL dump of the database (yes/no)"
            "$sched_label"
            "Schedule — days"
            "Schedule — times"
            "Off-site copy — send each backup to another machine"
            "Last result and next run"
        )
        keys=(now dest keep stacks state pg sched days times remote status)
        pick "Backup settings & schedule" "${opts[@]}" || return 0
        echo
        case "${keys[$PICK]}" in
            now) run_step "$SCRIPT_DIR/backup.sh"; ui_pause ;;
            dest) backup_edit_value BACKUP_DEST "Backup destination (a full path)" ;;
            keep) backup_edit_value MAX_BACKUPS "How many backups to keep" ;;
            stacks) backup_pick_stacks ;;
            state) backup_toggle BACKUP_STATE ;;
            pg) backup_toggle BACKUP_PG_DUMP ;;
            sched)
                if backup_schedule_installed; then
                    run_step "$SCRIPT_DIR/backup-schedule.sh" disable
                else
                    run_step "$SCRIPT_DIR/backup-schedule.sh" enable
                fi
                ui_pause ;;
            days) backup_pick_days ;;
            times) backup_edit_value BACKUP_TIMES "Times of day (24-hour HH:MM, comma-separated)" ;;
            remote) backup_remote_menu ;;
            status) run_step "$SCRIPT_DIR/backup-schedule.sh" status; ui_pause ;;
        esac
    done
}

# Ubuntu package updates (security and bug fixes) within the current
# release. Needs nothing from the lab; held packages (a pinned Docker
# version) stay held.
update_os_packages() {
    if ! command -v apt-get &>/dev/null; then
        ui_error "apt-get not found — this option is for Ubuntu."
        return 1
    fi
    echo "Refreshing the package lists (needs sudo)..."
    sudo apt-get update </dev/null || { ui_error "apt-get update failed — see above."; return 1; }
    echo
    local -a pkgs
    mapfile -t pkgs < <(apt list --upgradable 2>/dev/null | awk -F/ 'NR>1 && NF>1 {print $1}')
    if [ ${#pkgs[@]} -eq 0 ]; then
        ui_success "All packages are up to date."
    else
        echo -e "  ${BOLD}${#pkgs[@]} package(s) can be upgraded:${NC}"
        printf '%s  ' "${pkgs[@]}" | fold -s -w 72 | sed 's/^/    /'
        echo
        echo
        ui_confirm "Upgrade them now?" "Yes" || { echo "  Cancelled."; return 0; }
        echo
        sudo apt-get upgrade -y || { ui_error "apt-get upgrade failed — see above."; return 1; }
        echo
        ui_success "Packages upgraded."
    fi
    if [ -f /var/run/reboot-required ]; then
        ui_warning "A reboot is needed to finish (e.g. a new kernel): sudo reboot"
        is_docker || echo -e "    ${DIM}Stacks with lingering on start again by themselves after the reboot.${NC}"
    fi
}

show_about() {
    read_host_info
    local rt_label="none set up"
    if runtime_chosen; then
        rt_label="$(runtime_label) (active)"
        runtime_installed "$(other_runtime)" && rt_label+=", $(runtime_label_of "$(other_runtime)") (installed)"
    fi
    ui_section "AI-LAB $AI_ENGINEERING_LAB_VERSION"
    echo
    printf "  %-16s %s\n" "Project folder" "$PROJECT_DIR"
    printf "  %-16s %s\n" "Commit" "$(project_commit)"
    printf "  %-16s %s\n" "Host" "${_HOST}${_IP:+ ($_IP)} · ${_OS} · kernel ${_KERNEL}"
    printf "  %-16s %s\n" "Runtime" "$rt_label"
    printf "  %-16s %s\n" "Settings (.env)" "$AI_ENGINEERING_LAB_ENV_FILE"
    printf "  %-16s %s\n" "Server config" "$AI_ENGINEERING_LAB_CONF"
    if runtime_chosen; then
        is_docker && printf "  %-16s %s\n" "Compose projects" "$COMPOSE_DEPLOY_DIR"
        is_docker || printf "  %-16s %s\n" "Quadlets" "$QUADLET_DIR"
    fi
    printf "  %-16s %s\n" "Docs" "$REPO_URL"
}

# ──────────────────────────────────────────────────────────────
# Main menu
# ──────────────────────────────────────────────────────────────

# Entries are "key|label|help". Keys starting with "#" are group headings.
MENU=(
    "#|Stacks|"
    "install|Install a stack|Pick one stack and install or reinstall it. Stacks are grouped by what fits this server (it offers to scan first)."
    "install_all|Install all stacks for this server|Pick the stacks assigned to this server (grouped by what fits this machine, none pre-selected); what they need is added and everything installs in dependency order."
    "remove|Remove a stack|Remove one stack. Choose whether to keep its data (volumes) or delete it."
    "#|Services|"
    "health|Health check|Show each service's state, health check and port in a table."
    "urls|Service URLs|List the web and network addresses of the installed services."
    "logs|View service logs|Show the last 50 log lines of a service, then optionally follow them live."
    "restart|Restart a service|Restart one service or all of them, e.g. after editing .env."
    "resources|Resource usage|Show disk, memory, image and volume usage."
    "#|Maintenance|"
    "update|Update containers|Re-pull the pinned image versions and restart what changed."
    "upgrade|Upgrade images to the latest versions|Look up the newest image versions, update the pinned tags and restart."
    "backup|Back up now|Save stack volumes, a PostgreSQL SQL dump and the settings (.env, server list) to .tar.gz archives (e.g. on an external drive)."
    "backup_settings|Backup settings & schedule|Choose where backups go, how many to keep, which stacks and what they include, the days and times of the automatic backup, and an off-site copy on another machine over SSH."
    "env|Edit settings (.env)|Open the settings file (passwords, domains). Creates it from the template if missing."
    "#|System|"
    "scan|Scan this server|Read this machine's CPU, memory, disk, GPU, OS, provider, network and installed stacks, and save them as its server profile. Needs no root and changes nothing else."
    "servers|Set up multi-server mode|Turn multi-server mode on (or back to single server), define the servers and choose which stacks run on which. Other server options appear once it is on."
    "migrate|Migrate a stack to another server|Move a stack and its data to another server over SSH."
    "manage_servers|Add, remove or check servers|Multi-server only: list the servers, ask each one for its runtime, stacks and copy of the server list, or add and remove servers (scripts/servers.sh)."
    "sync_servers|Sync server list|Copy this server's server list to the other servers over SSH, e.g. after one couldn't be reached. Multi-server only."
    "fix_servers|Correct the server list|Multi-server only: a stack runs on a server while the server list has it on another (or none). Asks before updating the list to match what is installed (scripts/servers.sh fix). Shown only when that happens."
    "access|Network access|Choose the address the stack ports are published on: this server only, a private or Tailscale address, or every interface. Applying it installs the stacks again, which restarts them."
    "firewall|Firewall (UFW)|Open or close the stack ports in the UFW firewall."
    "osupdate|Update Ubuntu packages|Install security and bug-fix updates for the current Ubuntu release (apt upgrade)."
    "#|Container runtime|"
    "rt_status|Runtime status|Show Podman and Docker side by side (installed, active, running, enabled at boot, containers, volumes) and flag conflicts: both running, the inactive one starting at boot, the podman-docker shim, a stray DOCKER_HOST. Changes nothing."
    "rt_setup|Set up runtime|Pick the runtime the stacks start on (Podman or Docker) and set it up. Only shown before a runtime is set up."
    "rt_install_podman|Install Podman|Install Podman alongside Docker. Docker stays the active runtime until you switch."
    "rt_install_docker|Install Docker|Install Docker (rootful or rootless) alongside Podman. Podman stays the active runtime until you switch."
    "rt_switch|Switch active runtime|Move the installed stacks to the other runtime: stops them on the current one (keeping its containers and volumes), installs them on the other, copies their data (or starts fresh) and checks them, then stops the old runtime and disables it at boot (never uninstalls it). Rolls back if anything fails."
    "rt_activate|Make the other runtime active|The active runtime isn't installed: record the other installed one as active (offers to start stacks an earlier switch left stopped there)."
    "rt_rollback|Roll back unfinished switch|A switch was interrupted: stop what was started on the new runtime and bring the stacks back on the previous one."
    "rt_check|Check / repair runtime|Check the active runtime (daemon, lingering, socket) and re-run its setup script."
    "rt_update|Update runtime packages|Update an installed runtime's packages, or pin a Docker version."
    "rt_remove|Remove runtime $DESTRUCTIVE_TAG|Completely uninstall Podman or Docker (shows what goes, then asks you to type its name). Deletes ALL of its containers, images and volumes, including ones made outside this project. The active runtime is blocked while stacks are installed on it; afterwards the menu offers to make the other runtime active. Safe to run again to finish."
    "#|Danger zone|"
    "restore|Restore volumes from backup $DESTRUCTIVE_TAG|Replace a stack's current data with a backup archive."
    "reset|Uninstall / Reset $DESTRUCTIVE_TAG|Preview (dry run) or remove everything this project created here — stacks, data, images, configs, optionally firewall rules and settings — to start from scratch, or start fresh (back up, remove the stacks and images, install the same stacks again). Keeps the runtime, gum and lingering."
    "os|Upgrade Ubuntu release $DESTRUCTIVE_TAG|Upgrade to the next Ubuntu release. Stops all stacks and reboots."
    "#|Help|"
    "help|Help|Show what each option does (this list)."
    "about|About / version|Show the version, runtime and where settings are stored."
    "quit|Quit|Leave the menu. Your services keep running."
)

# Which menu entries apply right now: before setup only "Set up runtime";
# afterwards installing the missing runtime, switching (both installed),
# rolling back (a switch was interrupted) and the runtime's upkeep.
menu_entry_shown() {
    case "$1" in
        rt_setup) ! runtime_chosen ;;
        rt_install_podman) runtime_chosen && ! runtime_installed podman ;;
        rt_install_docker) runtime_chosen && ! runtime_installed docker ;;
        rt_switch) runtime_chosen && ! switch_pending && runtime_installed podman && runtime_installed docker ;;
        rt_rollback) switch_pending ;;
        rt_activate) runtime_chosen && ! switch_pending && ! runtime_installed "$AI_ENGINEERING_LAB_RUNTIME" \
                         && ! runtime_removal_pending && runtime_installed "$(other_runtime)" ;;
        rt_check|rt_update) runtime_chosen ;;
        rt_status) runtime_chosen || runtime_installed podman || runtime_installed docker ;;
        rt_remove) runtime_removable ;;
        sync_servers|manage_servers) [ "${DEPLOYMENT_MODE:-}" = multi ] ;;
        fix_servers) [ "${MISMATCH_FIXABLE:-0}" -gt 0 ] ;;
        *) return 0 ;;
    esac
}

show_help() {
    ui_section "What each option does"
    local entry key label help
    for entry in "${MENU[@]}"; do
        IFS='|' read -r key label help <<< "$entry"
        menu_entry_shown "$key" || continue
        if [ "$key" = "#" ]; then
            echo
            echo -e "  ${BOLD}${label}${NC}"
        else
            echo "    $label"
            echo -e "        ${DIM}${help}${NC}"
        fi
    done
    echo
    echo -e "  ${DIM}Keys: arrows/Enter to choose, Esc to go back (with gum); otherwise type the number, b or q.${NC}"
    echo -e "  ${DIM}Every option is also a script in scripts/ you can run directly. Docs: ${REPO_URL}${NC}"
}

_handle_action() {
    case "$1" in
        install) install_stack_menu ;;
        install_all) install_all ;;
        remove) remove_stack_menu ;;
        health) run_step "$SCRIPT_DIR/health.sh" ;;
        urls) show_service_urls ;;
        logs) view_service_logs ;;
        restart) run_step restart_menu ;;
        resources) show_resource_usage ;;
        update) run_step "$SCRIPT_DIR/update.sh" ;;
        upgrade) run_step "$SCRIPT_DIR/upgrade.sh" ;;
        backup) run_step "$SCRIPT_DIR/backup.sh" ;;
        backup_settings) backup_settings_menu ;;
        env) run_step edit_env ;;
        scan) run_step "$SCRIPT_DIR/scan-server.sh" ;;
        servers) run_step "$SCRIPT_DIR/setup-servers.sh" ;;
        migrate) run_step "$SCRIPT_DIR/migrate.sh" ;;
        sync_servers) run_step "$SCRIPT_DIR/sync-servers.sh" ;;
        fix_servers)
            run_step "$SCRIPT_DIR/servers.sh" fix
            PEER_PROBED_AT=0   # the next screen asks the servers again
            ;;
        manage_servers) run_step "$SCRIPT_DIR/servers.sh" ;;
        access) run_step "$SCRIPT_DIR/network-access.sh" ;;
        firewall) run_step "$SCRIPT_DIR/ufw-setup.sh" ;;
        rt_status) run_step "$SCRIPT_DIR/runtime-status.sh" ;;
        rt_setup) run_step rt_setup_menu ;;
        rt_check) run_step rt_check_menu ;;
        rt_install_podman) run_step rt_install_menu podman ;;
        rt_install_docker) run_step rt_install_menu docker ;;
        rt_switch) run_step rt_switch_menu ;;
        rt_rollback) run_step rt_rollback_menu ;;
        rt_activate) run_step rt_activate_menu ;;
        rt_update) run_step rt_update_menu ;;
        rt_remove) rt_remove_menu ;;
        osupdate) run_step update_os_packages ;;
        restore) confirm_then "Restoring replaces the current data of the stacks you pick. Continue?" "$SCRIPT_DIR/restore.sh" ;;
        reset) uninstall_menu ;;
        os) confirm_then "This upgrades Ubuntu, stops all stacks and reboots the server. Continue?" "$SCRIPT_DIR/upgrade-os.sh" ;;
        help) show_help ;;
        about) show_about ;;
        quit) quit ;;
    esac
}

# Runs the action, then refreshes the dashboard's status.json after the ones
# that can change what is installed or running (best effort, silent).
handle_action() {
    _handle_action "$1"
    case "$1" in
        install|install_all|remove|health|restart|update|upgrade|restore|reset|start_fresh|migrate)
            refresh_dashboard_status ;;
    esac
}

# The chosen main-menu action. Set by choose_action_gum / choose_action_plain.
ACTION_KEY="" ACTION_LABEL=""

# Gum: one arrow-key list; choosing a group heading just asks again.
# Returns non-zero on Esc.
choose_action_gum() {
    local -a labels=() keys=() names=() args=()
    local entry key label
    for entry in "${MENU[@]}"; do
        IFS='|' read -r key label _ <<< "$entry"
        menu_entry_shown "$key" || continue
        if [ "$key" = "#" ]; then
            labels+=("── ${label} ──")
        else
            labels+=("   ${label}")
        fi
        keys+=("$key")
        names+=("$label")
    done
    local -a shown=("${labels[@]}")
    ui_pad_all shown
    # Put the cursor back on the last action.
    if [ -n "$ACTION_LABEL" ]; then
        for (( i=0; i<${#labels[@]}; i++ )); do
            [ "${labels[$i]}" = "   ${ACTION_LABEL}" ] && args+=(--selected="${shown[$i]}")
        done
    fi
    local sel i h max
    h=${#labels[@]}
    max=$(ui_max_height)
    [ "$h" -gt "$max" ] && h=$max
    while true; do
        sel=$(printf '%s\n' "${shown[@]}" | gum choose "${args[@]}" \
            --header="What would you like to do?  (Esc to quit)" \
            --height="$h") || return 1
        for (( i=0; i<${#labels[@]}; i++ )); do
            if [ "${shown[$i]}" = "$sel" ] && [ "${keys[$i]}" != "#" ]; then
                ACTION_KEY="${keys[$i]}"
                ACTION_LABEL="${names[$i]}"
                return 0
            fi
        done
    done
}

# Plain: numbered list with group headings; asks again on bad input.
choose_action_plain() {
    local -a keys=() names=()
    local entry key label n=0
    echo -e "  ${BOLD}What would you like to do?${NC}"
    for entry in "${MENU[@]}"; do
        IFS='|' read -r key label _ <<< "$entry"
        menu_entry_shown "$key" || continue
        if [ "$key" = "#" ]; then
            echo
            echo -e "  ${DIM}${label}${NC}"
            continue
        fi
        [ "$key" = "quit" ] && continue
        n=$((n + 1))
        keys+=("$key")
        names+=("$label")
        if [[ "$label" == *"$DESTRUCTIVE_TAG"* ]]; then
            printf "   ${CYAN}%2d${NC}) ${RED}! %s${NC}\n" "$n" "$label"
        else
            printf "   ${CYAN}%2d${NC}) %s\n" "$n" "$label"
        fi
    done
    echo
    echo -e "    ${CYAN}h${NC}) Help    ${CYAN}q${NC}) Quit"
    echo
    local choice
    while true; do
        read_line "  Choose [1-$n, h, q]: " choice
        case "$choice" in
            q|Q) ACTION_KEY="quit"; ACTION_LABEL="Quit"; return 0 ;;
            h|H|"?") ACTION_KEY="help"; ACTION_LABEL="Help"; return 0 ;;
        esac
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "$n" ]; then
            ACTION_KEY="${keys[$((choice - 1))]}"
            ACTION_LABEL="${names[$((choice - 1))]}"
            return 0
        fi
        echo -e "  ${YELLOW}!${NC} \"$choice\" is not an option. Enter a number from 1 to $n, h or q."
    done
}

main_menu() {
    local rc
    while true; do
        # Header values are re-read only here, each time the main menu shows.
        refresh_states --no-sudo
        collect_header_info
        draw_header
        echo
        print_servers
        print_checks
        echo
        # Multi-server mode lists every server's stacks in print_servers.
        if [ "${DEPLOYMENT_MODE:-}" != multi ] || [ -n "${REGISTRY_ERROR:-}" ]; then
            print_services
            echo
        fi

        if [ "$HAS_GUM" = true ]; then
            choose_action_gum || quit
        else
            choose_action_plain
        fi
        [ "$ACTION_KEY" = "quit" ] && quit

        draw_header
        echo
        echo -e "  ${BLUE}▸${NC} ${BOLD}${ACTION_LABEL}${NC}"
        echo
        # Submenus need real states; this may ask for sudo under rootful Docker.
        if [ "$STATES_KNOWN" = false ]; then refresh_states; fi
        # Called in a condition so an unexpected error returns to the menu.
        rc=0
        WENT_BACK=false
        handle_action "$ACTION_KEY" || rc=$?
        repaint_header   # an editor, pager or apt may have reset the scroll region
        [ "$rc" -ne 0 ] && ui_error "Something went wrong (exit code $rc). See the output above."
        # Going back from a submenu returns straight to the main menu.
        [ "$WENT_BACK" = true ] || ui_pause
    done
}

# ──────────────────────────────────────────────────────────────
# Entry point
# ──────────────────────────────────────────────────────────────

if [ "${1:-}" = "--setup" ]; then
    exec "$SCRIPT_DIR/setup-servers.sh"
fi

if [ ! -t 0 ]; then
    echo "ai-engineering-lab.sh is interactive; run it in a terminal (see --help)." >&2
    exit 1
fi

# gum gives the menus arrow keys and spinners. The first time the menu starts
# without it, install it (Charm's apt repository, needs sudo) and restart the
# menu so it's used. If that fails or is cancelled, carry on with the plain
# menus and don't try again: ./scripts/install-gum.sh installs it by hand.
GUM_AUTO_INSTALL_MARK="$HOME/.config/ai-engineering-lab/gum-auto-install-failed"
auto_install_gum() {
    [ "$HAS_GUM" = false ] || return 0
    [ -z "${AI_ENGINEERING_LAB_NO_GUM:-}" ] || return 0
    [ -z "${AI_ENGINEERING_LAB_GUM_RESTARTED:-}" ] || return 0   # this run is the restart
    [ -t 1 ] || return 0
    [ ! -e "$GUM_AUTO_INSTALL_MARK" ] || return 0
    command -v apt-get &>/dev/null || return 0

    echo -e "  ${BOLD}gum isn't installed.${NC} Installing it for arrow-key menus (needs sudo)..."
    echo -e "  ${DIM}Skip this with AI_ENGINEERING_LAB_NO_GUM=1; Ctrl+C to cancel and use the plain menus.${NC}"
    echo
    local rc=0
    trap 'true' INT
    "$SCRIPT_DIR/install-gum.sh" --yes || rc=$?
    default_int_trap
    if [ "$rc" -eq 0 ] && command -v gum &>/dev/null; then
        echo
        echo "  Restarting the menu with gum..."
        exec env AI_ENGINEERING_LAB_GUM_RESTARTED=1 "$PROJECT_DIR/ai-engineering-lab.sh" "$@"
    fi
    mkdir -p "$(dirname "$GUM_AUTO_INSTALL_MARK")"
    touch "$GUM_AUTO_INSTALL_MARK"
    echo
    echo -e "  ${YELLOW}!${NC} Continuing with the plain menus. To install gum later: ./scripts/install-gum.sh"
    sleep 2
}
auto_install_gum "$@"

# Restore the terminal however the menu ends; redraw the header on resize.
trap restore_terminal EXIT
default_int_trap
trap 'exit 143' TERM
trap 'exit 129' HUP
trap repaint_header WINCH

# Straight into the menu: apart from gum above, nothing is installed or
# checked up front. The header shows what's missing; "Set up runtime" (or the first "Install a
# stack") chooses the runtime.
main_menu
