#!/usr/bin/env bash
# catalog.sh — Print the stack catalog as JSON: every stack with its tier,
# phase, role, RAM estimate, dependencies, skills, cloud equivalent, docs link,
# summary, services (with ports), images and volumes. It is built from the
# STACK_* arrays in lib-ai-engineering-lab.sh and needs nothing but bash.
#
# Usage: ./scripts/catalog.sh [output-file]
#   (no file)     Write to stdout
#   output-file   Write there (atomically). Refused inside this repository:
#                 the catalog is generated data, not a tracked file.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

# json_services <csv of units> — [{"unit","name","port","protocol"}]
json_services() {
    local -a units=()
    local u info name port proto out="" first=true
    IFS=',' read -ra units <<< "$1"
    for u in "${units[@]}"; do
        [ -n "$u" ] || continue
        info="${SERVICE_INFO[$u]:-}"
        IFS=: read -r name port proto <<< "$info"
        [ "$first" = true ] || out+=","
        first=false
        out+="{\"unit\":$(json_str "$u"),\"name\":$(json_str "${name:-$u}"),"
        if [ -n "${port:-}" ]; then out+="\"port\":$port,"; else out+="\"port\":null,"; fi
        out+="\"protocol\":$(json_str "${proto:-none}")}"
    done
    printf '[%s]' "$out"
}

json_stack() {
    local s="$1"
    printf '{'
    printf '"key":%s,' "$(json_str "$s")"
    printf '"name":%s,' "$(json_str "$(catalog_name "$s")")"
    printf '"status":%s,' "$(json_str "${STACK_STATUS[$s]}")"
    printf '"tier":%s,' "$(json_str "$(stack_tier "$s")")"
    printf '"phase":%s,' "$(json_str "${STACK_PHASE[$s]:-}")"
    printf '"role":%s,' "$(json_str "${STACK_ROLE[$s]:-}")"
    printf '"summary":%s,' "$(json_str "${STACK_SUMMARY[$s]:-}")"
    printf '"ram_mb":%s,' "${STACK_RAM_MB[$s]:-0}"
    printf '"min_ram_mb":%s,' "${STACK_MIN_RAM_MB[$s]:-0}"
    printf '"min_cpu":%s,' "${STACK_MIN_CPU[$s]:-1}"
    printf '"disk_gb":%s,' "${STACK_DISK_GB[$s]:-0}"
    printf '"arch":%s,' "$(json_str "${STACK_ARCH[$s]:-both}")"
    printf '"gpu":%s,' "$(json_str "${STACK_GPU[$s]:-none}")"
    printf '"min_vram_gb":%s,' "${STACK_MIN_VRAM_GB[$s]:-0}"
    printf '"web_ui":%s,' "$(json_list "${STACK_WEB_UI[$s]:-}")"
    printf '"build":%s,' "$(json_str "${STACK_BUILD[$s]:-pull}")"
    printf '"build_files":%s,' "$(json_list "${STACK_BUILD_FILES[$s]:-}")"
    printf '"books":%s,' "$(json_list "${STACK_BOOKS[$s]:-}")"
    printf '"depends":%s,' "$(json_list "${STACK_DEPENDS[$s]:-}")"
    printf '"s3_tested":%s,' "$(json_list "${STACK_S3_TESTED[$s]:-}")"
    printf '"skills":%s,' "$(json_list "${STACK_SKILLS[$s]:-}")"
    printf '"cloud_equivalent":%s,' "$(json_str "${STACK_CLOUD_EQUIV[$s]:-}")"
    printf '"docs_url":%s,' "$(json_str "${STACK_DOCS_URL[$s]:-}")"
    printf '"services":%s,' "$(json_services "${STACK_SERVICES[$s]:-}")"
    printf '"images":%s,' "$(json_list "${STACK_IMAGES[$s]:-}")"
    printf '"volumes":%s' "$(json_list "${STACK_VOLUMES[$s]:-}")"
    printf '}'
}

emit_catalog() {
    local s first=true
    printf '{"schema":%s,"version":%s,"generated":%s,' "$DASHBOARD_SCHEMA" "$(json_str "$(cat "$PROJECT_DIR/VERSION" 2>/dev/null || echo unknown)")" \
        "$(json_str "$(date -u +%Y-%m-%dT%H:%M:%SZ)")"
    printf '"tiers":['
    printf '{"id":"minimum","label":"Tier 1: minimum","note":"The first step; no GPU or API keys needed."},'
    printf '{"id":"recommended","label":"Tier 2: recommended","note":"The next step, where the server has room."},'
    printf '{"id":"optional","label":"Optional","note":"Never pre-selected."}'
    printf '],'
    printf '"phases":["1-database","2-pipelines","3-lakehouse","4-streaming","5-ai","6-mlops","platform"],'
    printf '"stacks":['
    while read -r s; do
        [ "$first" = true ] || printf ','
        first=false
        json_stack "$s"
    done < <(catalog_stacks)
    printf ']}\n'
}

if [ $# -eq 0 ]; then
    emit_catalog
    exit 0
fi

out="$1"
dir="$(cd "$(dirname "$out")" 2>/dev/null && pwd -P)" || { echo "catalog.sh: no such folder for $out" >&2; exit 1; }
project_real="$(cd "$PROJECT_DIR" && pwd -P)"
case "$dir/" in
    "$project_real"/*) echo "catalog.sh: refusing to write inside the repository ($project_real)" >&2; exit 1 ;;
esac
tmp=$(mktemp "$dir/.catalog.XXXXXX")
trap 'rm -f "$tmp"' EXIT
emit_catalog > "$tmp"
chmod 644 "$tmp"
mv -f "$tmp" "$dir/$(basename "$out")"
trap - EXIT
