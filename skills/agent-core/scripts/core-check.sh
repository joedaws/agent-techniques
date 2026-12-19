#!/usr/bin/env bash
# Lints core files: required sections present and in order, file short enough
# to re-load after compaction, and State, Practices and Changelog within
# their caps (limits in lib.sh), changelog lines dated. Run after every edit
# to a core file; the hook and sync run it too. Exit 1 on any problem.
set -o errexit
set -o nounset
set -o pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

usage() {
    printf 'Usage: %s [--core <name>] [--root <data-repo>]\n' "$(basename "$0")" >&2
}

# Prints one problem per line for a core file; prints nothing when clean.
core_problems() {
    local core_file="$1"
    local lines
    lines="$(wc -l < "${core_file}" | tr -d ' ')"
    ((lines <= MAX_CORE_LINES)) || printf '%s lines (max %s): trim State/Practices, run core-archive.sh\n' "${lines}" "${MAX_CORE_LINES}"
    awk -v sections="${CORE_SECTIONS[*]}" -v max_state="${MAX_STATE_LINES}" \
        -v max_practices="${MAX_PRACTICES_LINES}" -v max_changelog="${MAX_CHANGELOG_LINES}" '
        BEGIN { n = split(sections, want, /[ \n\t]+/); next_idx = 1 }
        /^## / {
            title = substr($0, 4); section = title
            if (next_idx <= n && title == want[next_idx]) next_idx++
            else if (title != "") { for (i = 1; i <= n; i++) if (want[i] == title) printf "section ## %s out of order\n", title }
            next
        }
        section == "State" && /^- / { state_lines++ }
        section == "Practices" && /^- / { practice_lines++ }
        section == "Changelog" && /^- / { changelog_lines++ }
        section == "Changelog" && /^- / && $0 !~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] / { printf "undated changelog line: %s\n", $0 }
        END {
            for (i = next_idx; i <= n; i++) printf "missing section ## %s\n", want[i]
            if (state_lines > max_state) printf "State has %d lines (max %d): replace stale lines\n", state_lines, max_state
            if (practice_lines > max_practices) printf "Practices has %d lines (max %d): merge or drop before adding\n", practice_lines, max_practices
            if (changelog_lines > max_changelog) printf "Changelog has %d entries (max %d): run core-archive.sh\n", changelog_lines, max_changelog
        }
    ' "${core_file}"
}

main() {
    local requested_root="" only_core=""
    while (($# > 0)); do
        case "$1" in
            --root) requested_root="${2:?--root needs a value}"; shift 2 ;;
            --core) only_core="${2:?--core needs a value}"; shift 2 ;;
            -h|--help) usage; exit 0 ;;
            *) usage; die "unknown argument: $1" ;;
        esac
    done
    local root names name problems failed=0
    root="$(resolve_root "${requested_root}")"
    if [[ -n "${only_core}" ]]; then require_core "${root}" "${only_core}"; names="${only_core}"; else names="$(list_cores "${root}")"; fi
    [[ -n "${names}" ]] || { log_info "no cores in ${root}/${CORES_DIR_NAME}; nothing to check"; return 0; }
    for name in ${names}; do
        problems="$(core_problems "$(core_file_path "${root}" "${name}")")"
        if [[ -z "${problems}" ]]; then printf 'ok   %s\n' "${name}"; continue; fi
        failed=1
        printf 'FAIL %s\n' "${name}"
        printf '%s\n' "${problems}" | sed 's/^/     /'
    done
    ((failed == 0))
}

main "$@"
