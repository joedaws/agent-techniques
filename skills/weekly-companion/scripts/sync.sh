#!/usr/bin/env bash
# Commits the data repo's tracked areas (weeks/, areas.md) and pushes, retrying
# network failures with exponential backoff. Cloud containers are reclaimed
# when idle, so anything not pushed is lost.
#
# Several sessions may write to the same branch (e.g. two phone sessions in
# one week). Before each push this rebases onto the remote branch. The week
# files are append-mostly, so .gitattributes marks them merge=union: both
# sides' new lines are kept instead of conflicting. A same-line edit on both
# sides therefore keeps BOTH versions; the agent must check for duplicates
# after a sync that reports "merged remote changes".
set -o errexit
set -o nounset
set -o pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

readonly MAX_PUSH_ATTEMPTS=4
# Overridable so tests need not wait through real backoff.
readonly INITIAL_BACKOFF_SECONDS="${WEEKLY_SYNC_BACKOFF_SECONDS:-2}"
readonly AREAS_FILE="areas.md"
readonly ATTRIBUTES_FILE=".gitattributes"
# Optional file listing extra repo-relative paths to commit, one per line
# (e.g. companion, jobs, cores, board). Blank lines and #-comments ignored.
readonly EXTRA_PATHS_FILE=".sync-paths"
# Optional file listing repo-relative validator scripts run before each commit.
readonly CHECKS_FILE=".sync-checks"
readonly UNION_PATTERNS=(
    "weeks/*/inbox.md merge=union"
    "weeks/*/log.md merge=union"
    "weeks/*/todos.md merge=union"
)

usage() {
    printf 'Usage: %s --message <commit msg> [--root <data-repo>] [--branch <name>]\n' "$(basename "$0")" >&2
}

# Adds any missing union-merge rules so concurrent appends never conflict.
ensure_union_attributes() {
    local root="$1"
    local attributes="${root}/${ATTRIBUTES_FILE}"
    local rule
    touch "${attributes}"
    for rule in "${UNION_PATTERNS[@]}"; do
        grep -qxF "${rule}" "${attributes}" || printf '%s\n' "${rule}" >> "${attributes}"
    done
}

# Prints the entries of a repo-relative path list (one per line; blank lines
# and #-comments ignored). Entries must stay inside the repo: absolute paths
# and ".." are refused rather than silently used.
read_path_list() {
    local root="$1"
    local list_name="$2"
    local entry
    [[ -f "${root}/${list_name}" ]] || return 0
    while IFS= read -r entry || [[ -n "${entry}" ]]; do
        entry="${entry%%#*}"
        entry="${entry//[[:space:]]/}"
        [[ -n "${entry}" ]] || continue
        [[ "${entry}" != /* && "${entry}" != *..* ]] || die "unsafe path in ${list_name}: ${entry}"
        printf '%s\n' "${entry}"
    done < "${root}/${list_name}"
}

# Prints the paths listed in .sync-paths that exist.
extra_sync_paths() {
    local root="$1"
    local entries entry
    entries="$(read_path_list "${root}" "${EXTRA_PATHS_FILE}")" || return 1
    for entry in ${entries}; do
        [[ -e "${root}/${entry}" ]] && printf '%s\n' "${entry}"
    done
    return 0
}

# Runs each validator listed in .sync-checks with --root; any failure stops
# the sync before anything is committed or pushed.
run_sync_checks() {
    local root="$1"
    local checks check
    checks="$(read_path_list "${root}" "${CHECKS_FILE}")" || return 1
    for check in ${checks}; do
        [[ -x "${root}/${check}" ]] || die "${CHECKS_FILE}: not an executable file: ${check}"
        "${root}/${check}" --root "${root}" >&2 \
            || die "check failed: ${check}; fix it, then sync again (nothing committed or pushed)"
    done
}

commit_changes() {
    local root="$1"
    local message="$2"
    local paths=("${WEEKS_DIR_NAME}" "${ATTRIBUTES_FILE}")
    [[ -e "${root}/${AREAS_FILE}" ]] && paths+=("${AREAS_FILE}")
    [[ -e "${root}/${EXTRA_PATHS_FILE}" ]] && paths+=("${EXTRA_PATHS_FILE}")
    [[ -e "${root}/${CHECKS_FILE}" ]] && paths+=("${CHECKS_FILE}")
    local extras extra
    # Assignment (not process substitution) so an unsafe entry aborts the sync.
    extras="$(extra_sync_paths "${root}")"
    for extra in ${extras}; do
        paths+=("${extra}")
    done
    git -C "${root}" add -- "${paths[@]}"
    if git -C "${root}" diff --cached --quiet; then
        log_info "no data changes to commit"
        return 0
    fi
    git -C "${root}" commit --quiet -m "${message}"
    log_info "committed: ${message}"
}

# Rebases local commits onto the remote branch if it has moved. Returns 0 when
# there is nothing to integrate or the remote is unreachable (the push then
# reports the failure); dies, leaving the repo as it was, on a real conflict.
integrate_remote() {
    local root="$1"
    local branch="$2"
    git -C "${root}" fetch --quiet origin "refs/heads/${branch}" 2>/dev/null || return 0
    git -C "${root}" merge-base --is-ancestor FETCH_HEAD HEAD && return 0
    if ! git -C "${root}" rebase --quiet --autostash FETCH_HEAD >/dev/null 2>&1; then
        local conflicted
        conflicted="$(git -C "${root}" diff --name-only --diff-filter=U | tr '\n' ' ')"
        git -C "${root}" rebase --abort
        die "remote ${branch} has conflicting changes in: ${conflicted:-unknown}; data is committed locally only"
    fi
    log_info "merged remote changes from origin/${branch}"
}

push_with_retry() {
    local root="$1"
    local branch="$2"
    local attempt=1
    local backoff="${INITIAL_BACKOFF_SECONDS}"
    while ! { integrate_remote "${root}" "${branch}" \
        && git -C "${root}" push --quiet -u origin "HEAD:refs/heads/${branch}"; }; do
        ((attempt < MAX_PUSH_ATTEMPTS)) \
            || die "push to ${branch} failed after ${MAX_PUSH_ATTEMPTS} attempts; data is committed locally only"
        log_info "push attempt ${attempt} failed; retrying in ${backoff}s"
        sleep "${backoff}"
        attempt=$((attempt + 1))
        backoff=$((backoff * 2))
    done
    log_info "pushed to origin/${branch}"
}

main() {
    local requested_root=""
    local message=""
    local branch=""
    while (($# > 0)); do
        case "$1" in
            --root) requested_root="${2:?--root needs a value}"; shift 2 ;;
            --message) message="${2:?--message needs a value}"; shift 2 ;;
            --branch) branch="${2:?--branch needs a value}"; shift 2 ;;
            -h|--help) usage; exit 0 ;;
            *) usage; die "unknown argument: $1" ;;
        esac
    done
    [[ -n "${message}" ]] || { usage; die "--message is required"; }

    local root
    root="$(resolve_root "${requested_root}")"
    [[ -d "${root}/${WEEKS_DIR_NAME}" ]] || die "no ${WEEKS_DIR_NAME}/ in ${root}; run week-init.sh first"
    if [[ -z "${branch}" ]]; then
        branch="$(git -C "${root}" symbolic-ref --quiet --short HEAD)" \
            || die "detached HEAD in ${root}; pass --branch <name>"
    fi

    ensure_union_attributes "${root}"
    run_sync_checks "${root}"
    commit_changes "${root}" "${message}"
    push_with_retry "${root}" "${branch}"
}

main "$@"
