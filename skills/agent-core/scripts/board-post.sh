#!/usr/bin/env bash
# Appends one post to this week's message board (board/<YYYY-Www>.md), the
# channel cores use to report on their area and pass info to each other and
# to the user. One post = one line, so union merges never conflict.
# Line grammar:
#   - <UTC time> from:<core|human> to:<core|all|human> kind:<kind>[ size:<s|m|l>] <text>
set -o errexit
set -o nounset
set -o pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

readonly HUMAN_PARTY="human"
readonly EVERYONE_PARTY="all"

usage() {
    cat >&2 <<USAGE
Usage: $(basename "$0") --from <core|human> --to <core|all|human> --kind <kind>
       [--size s|m|l] [--week YYYY-Www] [--root <data-repo>] [message...]
Kinds:${BOARD_KINDS}(cycle needs --size). Message comes from args or stdin.
USAGE
}

validate_party() {
    local root="$1"
    local party="$2"
    local allow_everyone="$3"
    [[ "${party}" == "${HUMAN_PARTY}" ]] && return 0
    [[ "${allow_everyone}" == "yes" && "${party}" == "${EVERYONE_PARTY}" ]] && return 0
    require_core "${root}" "${party}"
}

validate_kind_and_size() {
    local kind="$1"
    local size="$2"
    is_one_of "${BOARD_KINDS}" "${kind}" || die "unknown kind '${kind}' (one of:${BOARD_KINDS})"
    if [[ "${kind}" == "cycle" ]]; then
        is_one_of "${CYCLE_SIZES}" "${size}" || die "kind:cycle needs --size (one of:${CYCLE_SIZES})"
        return 0
    fi
    [[ -z "${size}" ]] || die "--size only applies to kind:cycle"
}

ensure_board_file() {
    local board_file="$1"
    local week_id="$2"
    [[ -f "${board_file}" ]] && return 0
    mkdir -p "$(dirname "${board_file}")"
    printf '# Board — %s\n\n' "${week_id}" > "${board_file}"
}

main() {
    local requested_root="" from="" to="" kind="" size="" week_id=""
    while (($# > 0)); do
        case "$1" in
            --root) requested_root="${2:?--root needs a value}"; shift 2 ;;
            --from) from="${2:?--from needs a value}"; shift 2 ;;
            --to) to="${2:?--to needs a value}"; shift 2 ;;
            --kind) kind="${2:?--kind needs a value}"; shift 2 ;;
            --size) size="${2:?--size needs a value}"; shift 2 ;;
            --week) week_id="${2:?--week needs a value}"; shift 2 ;;
            -h|--help) usage; exit 0 ;;
            --) shift; break ;;
            -*) usage; die "unknown argument: $1" ;;
            *) break ;;
        esac
    done
    [[ -n "${from}" && -n "${to}" && -n "${kind}" ]] || { usage; die "--from, --to and --kind are required"; }

    local root message
    root="$(resolve_root "${requested_root}")"
    validate_party "${root}" "${from}" "no"
    validate_party "${root}" "${to}" "yes"
    validate_kind_and_size "${kind}" "${size}"
    if (($# > 0)); then message="$(printf '%s ' "$@" | single_line)"; else message="$(single_line)"; fi
    [[ -n "${message}" ]] || die "empty message; nothing posted"
    week_id="${week_id:-$(current_week_id)}"
    validate_week_id "${week_id}"

    local board_file="${root}/${BOARD_DIR_NAME}/${week_id}.md"
    local size_field=""
    [[ -n "${size}" ]] && size_field=" size:${size}"
    ensure_board_file "${board_file}" "${week_id}"
    printf -- '- %s from:%s to:%s kind:%s%s %s\n' "$(date -u +%Y-%m-%dT%H:%MZ)" \
        "${from}" "${to}" "${kind}" "${size_field}" "${message}" >> "${board_file}"
    log_info "posted to ${board_file}"
}

main "$@"
