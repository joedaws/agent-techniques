#!/usr/bin/env bash
# Creates a new core file from the template. Cores are created only on the
# user's express direction: --directive must quote the user's words, and they
# are recorded in the core's changelog. The new core gets a 0% budget share
# until the user sets one.
set -o errexit
set -o nounset
set -o pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

TEMPLATE_FILE="$(cd "${SCRIPT_DIR}/../templates" && pwd)/core.md"
readonly TEMPLATE_FILE

usage() {
    printf 'Usage: %s --name <core> --title <text> --directive "<the user'"'"'s words>" [--root <data-repo>]\n' "$(basename "$0")" >&2
}

render_template() {
    local name="$1" title="$2" directive="$3"
    CORE_NAME="${name}" CORE_TITLE="${title}" CORE_DIRECTIVE="${directive}" \
        CORE_DATE="$(date -u +%Y-%m-%d)" awk '
        {
            gsub(/\{\{NAME\}\}/, ENVIRON["CORE_NAME"])
            gsub(/\{\{TITLE\}\}/, ENVIRON["CORE_TITLE"])
            gsub(/\{\{DATE\}\}/, ENVIRON["CORE_DATE"])
            gsub(/\{\{DIRECTIVE\}\}/, ENVIRON["CORE_DIRECTIVE"])
            print
        }' "${TEMPLATE_FILE}"
}

add_zero_share() {
    local budget_file="$1"
    local name="$2"
    [[ -f "${budget_file}" ]] || return 0
    printf -- '- %s: 0%% (new; user to set)\n' "${name}" >> "${budget_file}"
}

main() {
    local requested_root="" name="" title="" directive=""
    while (($# > 0)); do
        case "$1" in
            --root) requested_root="${2:?--root needs a value}"; shift 2 ;;
            --name) name="${2:?--name needs a value}"; shift 2 ;;
            --title) title="${2:?--title needs a value}"; shift 2 ;;
            --directive) directive="${2:?--directive needs a value}"; shift 2 ;;
            -h|--help) usage; exit 0 ;;
            *) usage; die "unknown argument: $1" ;;
        esac
    done
    [[ -n "${name}" && -n "${title}" ]] || { usage; die "--name and --title are required"; }
    [[ -n "${directive//[[:space:]]/}" ]] \
        || die "--directive is required: cores are created only when the user expressly asks"
    validate_core_name "${name}"
    [[ "${name}.md" != "${BUDGET_FILE_NAME}" ]] || die "'${name}' is reserved"
    directive="$(printf '%s' "${directive}" | single_line | tr '"' "'")"

    local root core_file
    root="$(resolve_root "${requested_root}")"
    core_file="$(core_file_path "${root}" "${name}")"
    [[ ! -e "${core_file}" ]] || die "core already exists: ${core_file}"
    mkdir -p "$(dirname "${core_file}")"
    render_template "${name}" "${title}" "${directive}" > "${core_file}"
    add_zero_share "${root}/${CORES_DIR_NAME}/${BUDGET_FILE_NAME}" "${name}"
    log_info "created ${core_file}; fill in the (user) sections with the user"
}

main "$@"
