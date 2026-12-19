#!/usr/bin/env bash
# Reports each core's token-budget use for a week. Agents cannot see the
# account's real usage meter, so spend is tracked in cycle units: every cycle
# a core runs is posted as kind:cycle with a size (s=1, m=3, l=8 units).
# cores/budget.md sets the weekly unit cap and each core's share of it.
set -o errexit
set -o nounset
set -o pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

readonly UNITS_SMALL=1
readonly UNITS_MEDIUM=3
readonly UNITS_LARGE=8
readonly FULL_SHARE_PERCENT=100

usage() {
    printf 'Usage: %s [--week YYYY-Www] [--core <name>] [--root <data-repo>]\n' "$(basename "$0")" >&2
}

read_weekly_cap() {
    local budget_file="$1"
    local cap
    cap="$(sed -n 's/^Weekly units:[[:space:]]*\([0-9][0-9]*\)[[:space:]]*$/\1/p' "${budget_file}" | head -n 1)"
    [[ -n "${cap}" ]] || die "no 'Weekly units: N' line in ${budget_file}"
    printf '%s\n' "${cap}"
}

# Prints "<core>\t<share>" lines from "- <core>: NN%" entries.
read_shares() {
    local budget_file="$1"
    sed -n 's/^- \([a-z][a-z0-9-]*\):[[:space:]]*\([0-9][0-9]*\)%.*/\1\t\2/p' "${budget_file}"
}

# Prints "<core>\t<units>\t<cycles>" from the week's kind:cycle posts.
read_spend() {
    local board_file="$1"
    [[ -f "${board_file}" ]] || return 0
    awk -v s="${UNITS_SMALL}" -v m="${UNITS_MEDIUM}" -v l="${UNITS_LARGE}" '
        BEGIN { weight["s"] = s; weight["m"] = m; weight["l"] = l }
        /^- / && / kind:cycle / {
            from = ""; size = ""
            for (i = 1; i <= NF; i++) {
                if ($i ~ /^from:/) from = substr($i, 6)
                if ($i ~ /^size:/) size = substr($i, 6)
            }
            if (from != "" && (size in weight)) { units[from] += weight[size]; cycles[from]++ }
        }
        END { for (c in units) printf "%s\t%d\t%d\n", c, units[c], cycles[c] }
    ' "${board_file}"
}

print_report() {
    local cap="$1" shares="$2" spend="$3" only_core="$4"
    printf '%s\n' "${shares}" | awk -F'\t' -v cap="${cap}" -v only="${only_core}" -v spend="${spend}" '
        BEGIN {
            n = split(spend, rows, "\n")
            for (i = 1; i <= n; i++) { split(rows[i], f, "\t"); used[f[1]] = f[2]; cycles[f[1]] = f[3] }
        }
        $1 == "" { next }
        only != "" && $1 != only { next }
        {
            allowance = int(cap * $2 / 100)
            u = used[$1] + 0
            status = (u > allowance) ? "OVER" : (u * 4 >= allowance * 3 ? "near" : "ok")
            printf "%-16s share %3d%%  used %3d/%-3d units  %2d cycles  %s\n", $1, $2, u, allowance, cycles[$1] + 0, status
        }
    '
}

main() {
    local requested_root="" week_id="" only_core=""
    while (($# > 0)); do
        case "$1" in
            --root) requested_root="${2:?--root needs a value}"; shift 2 ;;
            --week) week_id="${2:?--week needs a value}"; shift 2 ;;
            --core) only_core="${2:?--core needs a value}"; shift 2 ;;
            -h|--help) usage; exit 0 ;;
            *) usage; die "unknown argument: $1" ;;
        esac
    done
    week_id="${week_id:-$(current_week_id)}"
    validate_week_id "${week_id}"
    [[ -z "${only_core}" ]] || validate_core_name "${only_core}"

    local root budget_file cap shares spend total
    root="$(resolve_root "${requested_root}")"
    budget_file="${root}/${CORES_DIR_NAME}/${BUDGET_FILE_NAME}"
    [[ -f "${budget_file}" ]] || die "no budget file: ${budget_file}"
    cap="$(read_weekly_cap "${budget_file}")"
    shares="$(read_shares "${budget_file}")"
    [[ -n "${shares}" ]] || die "no '- <core>: NN%' shares in ${budget_file}"
    [[ -z "${only_core}" ]] || grep -q "^${only_core}"$'\t' <<<"${shares}" \
        || die "no share for core '${only_core}' in ${budget_file}"
    spend="$(read_spend "${root}/${BOARD_DIR_NAME}/${week_id}.md")"

    [[ -n "${only_core}" ]] || printf 'Budget %s: %s units/week\n' "${week_id}" "${cap}"
    print_report "${cap}" "${shares}" "${spend}" "${only_core}"
    total="$(printf '%s\n' "${shares}" | awk -F'\t' '{ t += $2 } END { print t + 0 }')"
    ((total == FULL_SHARE_PERCENT)) || log_info "shares total ${total}%, not ${FULL_SHARE_PERCENT}%; ask the user to rebalance"
}

main "$@"
