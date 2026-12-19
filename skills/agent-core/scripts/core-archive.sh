#!/usr/bin/env bash
# Moves all but the newest changelog entries of a core file into
# cores/history/<name>.md, which is never re-loaded into context. This is the
# only allowed edit to existing changelog entries: they are moved, not lost.
set -o errexit
set -o nounset
set -o pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

usage() {
    printf 'Usage: %s --core <name> [--keep N] [--root <data-repo>]\n' "$(basename "$0")" >&2
}

count_changelog_entries() {
    local core_file="$1"
    awk '/^## / { in_log = ($0 == "## Changelog"); next } in_log && /^- / { n++ } END { print n + 0 }' "${core_file}"
}

# Prints the core file with the oldest $2 changelog entries removed (mode
# keep) or only those entries (mode moved).
split_changelog() {
    local core_file="$1"
    local drop="$2"
    local mode="$3"
    awk -v drop="${drop}" -v mode="${mode}" '
        /^## / { in_log = ($0 == "## Changelog") }
        in_log && /^- / && seen < drop { seen++; if (mode == "moved") print; next }
        mode == "keep" { print }
    ' "${core_file}"
}

ensure_history_file() {
    local history_file="$1"
    local name="$2"
    [[ -f "${history_file}" ]] && return 0
    mkdir -p "$(dirname "${history_file}")"
    printf '# Changelog history — %s\n\nOlder entries archived from cores/%s.md, oldest first. Not re-loaded.\n\n' \
        "${name}" "${name}" > "${history_file}"
}

main() {
    local requested_root="" name="" keep="${MAX_CHANGELOG_LINES}"
    while (($# > 0)); do
        case "$1" in
            --root) requested_root="${2:?--root needs a value}"; shift 2 ;;
            --core) name="${2:?--core needs a value}"; shift 2 ;;
            --keep) keep="${2:?--keep needs a value}"; shift 2 ;;
            -h|--help) usage; exit 0 ;;
            *) usage; die "unknown argument: $1" ;;
        esac
    done
    [[ -n "${name}" ]] || { usage; die "--core is required"; }
    [[ "${keep}" =~ ^[0-9]+$ ]] || die "--keep must be a number"
    ((keep >= 1 && keep <= MAX_CHANGELOG_LINES)) || die "--keep must be 1-${MAX_CHANGELOG_LINES}"

    local root core_file entries drop history_file staged
    root="$(resolve_root "${requested_root}")"
    require_core "${root}" "${name}"
    core_file="$(core_file_path "${root}" "${name}")"
    entries="$(count_changelog_entries "${core_file}")"
    drop=$((entries - keep))
    ((drop > 0)) || { log_info "${name}: ${entries} changelog entries, nothing to archive"; return 0; }

    history_file="${root}/${CORES_DIR_NAME}/${HISTORY_DIR_NAME}/${name}.md"
    ensure_history_file "${history_file}" "${name}"
    staged="$(mktemp -t agent-core-archive.XXXXXX)"
    split_changelog "${core_file}" "${drop}" keep > "${staged}"
    split_changelog "${core_file}" "${drop}" moved >> "${history_file}"
    mv "${staged}" "${core_file}"
    log_info "${name}: archived ${drop} changelog entries to ${history_file}"
}

main "$@"
