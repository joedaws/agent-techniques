#!/usr/bin/env bash
# One-time (re-runnable) setup of agent cores in a data repo: installs this
# skill, creates cores/ and board/, seeds cores/budget.md, registers the
# SessionStart hook that re-loads a session's core after compaction, and
# writes the managed CLAUDE.md block. Never overwrites existing core files,
# bindings or the budget.
set -o errexit
set -o nounset
set -o pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

SKILL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
readonly SKILL_DIR
readonly SKILL_NAME="agent-core"
readonly BLOCK_START="<!-- ${SKILL_NAME}:start -->"
readonly BLOCK_END="<!-- ${SKILL_NAME}:end -->"
# Single-quoted on purpose: Claude Code expands $CLAUDE_PROJECT_DIR when it runs the hook.
# shellcheck disable=SC2016
readonly HOOK_COMMAND='"$CLAUDE_PROJECT_DIR"/.claude/skills/agent-core/scripts/core-context.sh'
readonly UNION_RULES=("board/*.md merge=union" "cores/.bindings merge=union")
readonly SYNC_PATHS=("cores" "board")
readonly SYNC_CHECKS=(".claude/skills/agent-core/scripts/core-check.sh")

usage() {
    printf 'Usage: %s --target <data-repo-dir>\n' "$(basename "$0")" >&2
}

install_skill() {
    local target="$1"
    local destination="${target}/.claude/skills/${SKILL_NAME}"
    [[ "${destination}" != "${SKILL_DIR}" ]] || die "target already hosts this skill copy: ${target}"
    mkdir -p "${target}/.claude/skills"
    rm -rf "${destination}"
    cp -R "${SKILL_DIR}" "${destination}"
    log_info "installed skill into ${destination}"
}

seed_layout() {
    local target="$1"
    local cores_dir="${target}/${CORES_DIR_NAME}"
    mkdir -p "${cores_dir}" "${target}/${BOARD_DIR_NAME}"
    [[ -e "${cores_dir}/${BUDGET_FILE_NAME}" ]] || cp "${SKILL_DIR}/templates/budget.md" "${cores_dir}/${BUDGET_FILE_NAME}"
    [[ -e "${cores_dir}/${BINDINGS_FILE_NAME}" ]] \
        || printf '# session-id<TAB>core<TAB>bound-at (UTC); latest line per session wins\n' > "${cores_dir}/${BINDINGS_FILE_NAME}"
    # Keeps board/ in git before its first post.
    [[ -n "$(ls -A "${target}/${BOARD_DIR_NAME}")" ]] || : > "${target}/${BOARD_DIR_NAME}/.gitkeep"
}

# Appends each line of $2.. to file $1 unless already present.
append_missing_lines() {
    local file="$1"
    shift
    local line
    touch "${file}"
    for line in "$@"; do
        grep -qxF "${line}" "${file}" || printf '%s\n' "${line}" >> "${file}"
    done
}

register_hook() {
    local target="$1"
    local settings="${target}/.claude/settings.json"
    local hook_entry
    hook_entry="$(printf '{"hooks":[{"type":"command","command":%s}]}' "$(jq -Rn --arg c "${HOOK_COMMAND}" '$c')")"
    if [[ ! -f "${settings}" ]]; then
        jq -n --argjson entry "${hook_entry}" '{hooks: {SessionStart: [$entry]}}' > "${settings}"
        log_info "created ${settings} with SessionStart hook"
        return 0
    fi
    if jq -e --arg c "${HOOK_COMMAND}" '[.hooks.SessionStart[]?.hooks[]?.command] | index($c)' "${settings}" >/dev/null; then
        log_info "SessionStart hook already registered"
        return 0
    fi
    local staged
    staged="$(mktemp -t agent-core-settings.XXXXXX)"
    jq --argjson entry "${hook_entry}" '.hooks.SessionStart = ((.hooks.SessionStart // []) + [$entry])' "${settings}" > "${staged}"
    mv "${staged}" "${settings}"
    log_info "added SessionStart hook to ${settings}"
}

# Replaces the managed block in CLAUDE.md, or appends it if absent.
write_claude_md_block() {
    local target="$1"
    local claude_md="${target}/CLAUDE.md"
    local staged
    staged="$(mktemp -t agent-core-claude.XXXXXX)"
    if [[ -f "${claude_md}" ]]; then
        awk -v start="${BLOCK_START}" -v end="${BLOCK_END}" '
            $0 == start { skipping = 1; next }
            skipping && $0 == end { skipping = 0; next }
            !skipping { print }
        ' "${claude_md}" > "${staged}"
    fi
    cat "${SKILL_DIR}/templates/CLAUDE.md" >> "${staged}"
    mv "${staged}" "${claude_md}"
    log_info "wrote managed block to ${claude_md}"
}

main() {
    local target=""
    while (($# > 0)); do
        case "$1" in
            --target) target="${2:?--target needs a value}"; shift 2 ;;
            -h|--help) usage; exit 0 ;;
            *) usage; die "unknown argument: $1" ;;
        esac
    done
    [[ -n "${target}" ]] || { usage; die "--target is required"; }
    [[ -d "${target}" ]] || die "target does not exist: ${target}"
    command -v jq >/dev/null 2>&1 || die "jq is required to edit .claude/settings.json"
    target="$(cd "${target}" && pwd)"
    git -C "${target}" rev-parse --git-dir >/dev/null 2>&1 || die "target is not a git repo: ${target}"

    install_skill "${target}"
    seed_layout "${target}"
    append_missing_lines "${target}/.gitattributes" "${UNION_RULES[@]}"
    append_missing_lines "${target}/.sync-paths" "${SYNC_PATHS[@]}"
    append_missing_lines "${target}/.sync-checks" "${SYNC_CHECKS[@]}"
    register_hook "${target}"
    write_claude_md_block "${target}"
}

main "$@"
