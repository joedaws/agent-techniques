#!/usr/bin/env bash
# Binds a session id (as printed by core-context.sh) to an existing core, so
# the SessionStart hook re-loads that core after every compaction. A session
# may be re-bound; the latest binding wins. Bindings are committed with the
# data repo so they survive container restarts.
set -o errexit
set -o nounset
set -o pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

usage() {
    printf 'Usage: %s --core <name> --session <id> [--root <data-repo>]\n' "$(basename "$0")" >&2
}

main() {
    local requested_root="" name="" session_id=""
    while (($# > 0)); do
        case "$1" in
            --root) requested_root="${2:?--root needs a value}"; shift 2 ;;
            --core) name="${2:?--core needs a value}"; shift 2 ;;
            --session) session_id="${2:?--session needs a value}"; shift 2 ;;
            -h|--help) usage; exit 0 ;;
            *) usage; die "unknown argument: $1" ;;
        esac
    done
    [[ -n "${name}" && -n "${session_id}" ]] || { usage; die "--core and --session are required"; }
    validate_session_id "${session_id}"

    local root
    root="$(resolve_root "${requested_root}")"
    require_core "${root}" "${name}"
    local bindings="${root}/${CORES_DIR_NAME}/${BINDINGS_FILE_NAME}"
    printf '%s\t%s\t%s\n' "${session_id}" "${name}" "$(date -u +%Y-%m-%dT%H:%MZ)" >> "${bindings}"
    log_info "bound session ${session_id} to core ${name}"
}

main "$@"
