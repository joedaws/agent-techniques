#!/usr/bin/env bash
# Shared helpers for the agent-core scripts. Source, do not execute.
# Callers set their own strict-mode preamble before sourcing.
# The constants below are consumed by the scripts that source this file,
# which shellcheck cannot see when linting lib.sh on its own.
# shellcheck disable=SC2034

readonly CORES_DIR_NAME="cores"
readonly BOARD_DIR_NAME="board"
readonly BINDINGS_FILE_NAME=".bindings"
readonly BUDGET_FILE_NAME="budget.md"
# Archived changelog entries: cores/history/<name>.md, never re-loaded.
readonly HISTORY_DIR_NAME="history"
# Usage snapshots from session records: cores/usage/<YYYY-Www>.tsv.
readonly USAGE_DIR_NAME="usage"
readonly USAGE_NUMBER_PATTERN='^[0-9]+([.][0-9]+)?$'
readonly LIMIT_STATUS_PATTERN='^[a-z_]{1,40}$'
# Size limits for a core file, which is re-loaded after every compaction.
readonly MAX_CORE_LINES=150
readonly MAX_STATE_LINES=25
readonly MAX_PRACTICES_LINES=15
readonly MAX_CHANGELOG_LINES=10
readonly CORE_NAME_PATTERN='^[a-z][a-z0-9-]{1,30}$'
readonly WEEK_ID_PATTERN='^[0-9]{4}-W[0-9]{2}$'
readonly SESSION_ID_PATTERN='^[A-Za-z0-9_-]{1,128}$'
# Board kinds: what a post is for. ask-human = needs the user's decision.
readonly BOARD_KINDS=" status handoff request answer ask-human cycle "
# Cycle sizes, cheapest first. Weights live in budget-report.sh.
readonly CYCLE_SIZES=" s m l "
# Sections every core file must have, in order.
readonly CORE_SECTIONS=(Mission Scope Sources Cadence Permissions Practices State Changelog)

log_info() {
    printf '[%s] INFO  %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >&2
}

die() {
    printf '[%s] ERROR %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >&2
    exit 1
}

# ISO-8601 week id for "now" in UTC (%G/%V work in GNU and BSD date).
current_week_id() {
    date -u +%G-W%V
}

validate_week_id() {
    local week_id="$1"
    [[ "${week_id}" =~ ${WEEK_ID_PATTERN} ]] \
        || die "invalid week id '${week_id}' (expected YYYY-Www, e.g. 2026-W51)"
}

validate_core_name() {
    local name="$1"
    [[ "${name}" =~ ${CORE_NAME_PATTERN} ]] \
        || die "invalid core name '${name}' (lowercase letters, digits, '-'; 2-31 chars)"
}

validate_session_id() {
    local session_id="$1"
    [[ "${session_id}" =~ ${SESSION_ID_PATTERN} ]] \
        || die "invalid session id '${session_id}'"
}

# True when $2 is one of the space-separated words in $1.
is_one_of() {
    local allowed="$1"
    local word="$2"
    [[ -n "${word}" && "${allowed}" == *" ${word} "* ]]
}

# Resolves the data-repo root: explicit argument, else the git toplevel of $PWD.
resolve_root() {
    local requested_root="$1"
    if [[ -n "${requested_root}" ]]; then
        [[ -d "${requested_root}" ]] || die "root directory does not exist: ${requested_root}"
        (cd "${requested_root}" && pwd)
        return 0
    fi
    git rev-parse --show-toplevel 2>/dev/null \
        || die "not inside a git repo; pass --root <data-repo-dir>"
}

core_file_path() {
    local root="$1"
    local name="$2"
    printf '%s/%s/%s.md\n' "${root}" "${CORES_DIR_NAME}" "${name}"
}

require_core() {
    local root="$1"
    local name="$2"
    validate_core_name "${name}"
    [[ -f "$(core_file_path "${root}" "${name}")" ]] \
        || die "no such core: ${name} (expected $(core_file_path "${root}" "${name}"))"
}

# Lists core names (one per line), from cores/*.md minus the budget file.
list_cores() {
    local root="$1"
    local file name
    for file in "${root}/${CORES_DIR_NAME}"/*.md; do
        [[ -f "${file}" ]] || continue
        name="$(basename "${file}" .md)"
        [[ "${name}.md" == "${BUDGET_FILE_NAME}" ]] && continue
        printf '%s\n' "${name}"
    done
}

# Collapses a message to one line so each board post stays one parseable line.
single_line() {
    tr '\r\n\t' '   ' | sed -e 's/  */ /g' -e 's/^ //' -e 's/ $//'
}
