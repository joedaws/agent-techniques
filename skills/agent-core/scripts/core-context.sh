#!/usr/bin/env bash
# SessionStart hook: prints the agent core bound to this session so it is
# re-loaded on startup, resume and after every compaction. Reads the hook's
# JSON from stdin (session_id, source). Output goes into the agent's context,
# so it is kept short. Never fails the session: problems are reported as text.
set -o errexit
set -o nounset
set -o pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

readonly BOARD_DIGEST_LINES=15
readonly BOARD_WEEKS_SCANNED=2

usage() {
    printf 'Usage: %s [--root <data-repo>] [--session <id>] < hook-input.json\n' "$(basename "$0")" >&2
}

# Extracts a top-level string field from the hook JSON without needing jq.
json_string_field() {
    local json="$1"
    local field="$2"
    printf '%s' "${json}" | tr '\n' ' ' \
        | sed -n "s/.*\"${field}\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p"
}

# Prints the core bound to a session id; the latest binding wins.
bound_core() {
    local root="$1"
    local session_id="$2"
    local bindings="${root}/${CORES_DIR_NAME}/${BINDINGS_FILE_NAME}"
    [[ -f "${bindings}" ]] || return 0
    awk -F'\t' -v id="${session_id}" '$1 == id { core = $2 } END { if (core != "") print core }' "${bindings}"
}

print_board_digest() {
    local root="$1"
    local name="$2"
    local files
    files="$(find "${root}/${BOARD_DIR_NAME}" -maxdepth 1 -name '*-W*.md' 2>/dev/null \
        | sort | tail -n "${BOARD_WEEKS_SCANNED}")"
    [[ -n "${files}" ]] || { printf '(board is empty)\n'; return 0; }
    # shellcheck disable=SC2086 # word splitting on newlines (IFS) is intended
    grep -hE "^- .* to:(${name}|all) " ${files} | tail -n "${BOARD_DIGEST_LINES}" || printf '(nothing addressed to you)\n'
}

print_budget_share() {
    local root="$1"
    local name="$2"
    local budget="${root}/${CORES_DIR_NAME}/${BUDGET_FILE_NAME}"
    [[ -f "${budget}" ]] || { printf '(no budget file)\n'; return 0; }
    grep -E "^- ${name}:" "${budget}" || printf '(no share set for %s; ask the user)\n' "${name}"
}

print_bound() {
    local root="$1"
    local name="$2"
    local core_file
    core_file="$(core_file_path "${root}" "${name}")"
    if [[ ! -f "${core_file}" ]]; then
        printf "This session is bound to core '%s', but %s is missing. Ask the user.\n" "${name}" "${core_file}"
        return 0
    fi
    local problems
    if ! problems="$("${SCRIPT_DIR}/core-check.sh" --root "${root}" --core "${name}" 2>&1)"; then
        printf 'WARNING: your core file is over its limits. Fix it first (see the agent-core\n'
        printf 'skill, "Keeping the core file small"); sync refuses to push until it passes:\n%s\n\n' "${problems}"
    fi
    printf "You are the '%s' agent core. Your core file (below) is the source of truth;\n" "${name}"
    printf 'trust it over conversation memory. Follow the agent-core skill for how to\n'
    printf 'run cycles, use the board, spend budget, and edit this file.\n\n'
    cat "${core_file}"
    printf '\n## Budget share\n'
    print_budget_share "${root}" "${name}"
    printf '\n## Board: latest posts to you or all\n'
    print_board_digest "${root}" "${name}"
}

print_unbound() {
    local root="$1"
    local session_id="$2"
    local cores
    cores="$(list_cores "${root}" | tr '\n' ' ')"
    printf 'No agent core is bound to this session. Cores in this repo: %s\n' "${cores:-none}"
    printf 'If the user (or your conversation summary) says this session is one of them, bind it:\n'
    printf '  %s/core-bind.sh --core <name> --session %s\n' "${SCRIPT_DIR}" "${session_id:-<id>}"
    printf 'then read cores/<name>.md. Otherwise do not act as a core, and never create\n'
    printf 'a new core unless the user expressly asks for one.\n'
}

main() {
    local requested_root="" session_id=""
    while (($# > 0)); do
        case "$1" in
            --root) requested_root="${2:?--root needs a value}"; shift 2 ;;
            --session) session_id="${2:?--session needs a value}"; shift 2 ;;
            -h|--help) usage; exit 0 ;;
            *) usage; die "unknown argument: $1" ;;
        esac
    done
    local hook_input="" source=""
    [[ -t 0 ]] || hook_input="$(cat)"
    [[ -n "${session_id}" ]] || session_id="$(json_string_field "${hook_input}" session_id)"
    source="$(json_string_field "${hook_input}" source)"

    local root
    root="$(resolve_root "${requested_root:-${CLAUDE_PROJECT_DIR:-}}")"
    [[ -d "${root}/${CORES_DIR_NAME}" ]] || exit 0

    printf '# Agent core context (session start: %s; hook session id: %s)\n\n' \
        "${source:-manual}" "${session_id:-unknown}"
    local name=""
    [[ -n "${session_id}" ]] && name="$(bound_core "${root}" "${session_id}")"
    if [[ -n "${name}" ]]; then
        print_bound "${root}" "${name}"
    else
        print_unbound "${root}" "${session_id}"
    fi
}

main "$@"
