#!/usr/bin/env bash
# Prints a week's board posts, optionally only those addressed to one party
# (which includes posts to "all") or of one kind.
set -o errexit
set -o nounset
set -o pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

usage() {
    printf 'Usage: %s [--week YYYY-Www] [--to <core|human>] [--kind <kind>] [--root <data-repo>]\n' "$(basename "$0")" >&2
}

main() {
    local requested_root="" week_id="" to="" kind=""
    while (($# > 0)); do
        case "$1" in
            --root) requested_root="${2:?--root needs a value}"; shift 2 ;;
            --week) week_id="${2:?--week needs a value}"; shift 2 ;;
            --to) to="${2:?--to needs a value}"; shift 2 ;;
            --kind) kind="${2:?--kind needs a value}"; shift 2 ;;
            -h|--help) usage; exit 0 ;;
            *) usage; die "unknown argument: $1" ;;
        esac
    done
    week_id="${week_id:-$(current_week_id)}"
    validate_week_id "${week_id}"
    [[ -z "${kind}" ]] || is_one_of "${BOARD_KINDS}" "${kind}" || die "unknown kind '${kind}'"
    [[ -z "${to}" ]] || [[ "${to}" =~ ${CORE_NAME_PATTERN} ]] || die "invalid --to '${to}'"

    local root board_file
    root="$(resolve_root "${requested_root}")"
    board_file="${root}/${BOARD_DIR_NAME}/${week_id}.md"
    [[ -f "${board_file}" ]] || { log_info "no board for ${week_id}"; return 0; }
    awk -v to="${to}" -v kind="${kind}" '
        !/^- / { next }
        to != "" && index($0, " to:" to " ") == 0 && index($0, " to:all ") == 0 { next }
        kind != "" && index($0, " kind:" kind " ") == 0 { next }
        { print }
    ' "${board_file}"
}

main "$@"
