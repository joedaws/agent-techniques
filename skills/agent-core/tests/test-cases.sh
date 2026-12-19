#!/usr/bin/env bash
# Test cases sourced by run-tests.sh. Helpers (new_data_repo, assert_*, fail,
# SCRIPTS_DIR, WORK_DIR) come from the runner.

readonly TEST_WEEK="2026-W51"

# A bootstrapped data repo with two cores and a 60-unit budget.
new_core_repo() {
    local repo
    repo="$(new_data_repo)"
    "${SCRIPTS_DIR}/bootstrap.sh" --target "${repo}" 2>/dev/null
    "${SCRIPTS_DIR}/core-new.sh" --root "${repo}" --name alpha --title "Alpha" --directive "make alpha" 2>/dev/null
    "${SCRIPTS_DIR}/core-new.sh" --root "${repo}" --name beta --title "Beta" --directive "make beta" 2>/dev/null
    sed -i.bak -e 's/^- alpha: 0%.*/- alpha: 50%/' -e 's/^- beta: 0%.*/- beta: 50%/' "${repo}/cores/budget.md"
    rm -f "${repo}/cores/budget.md.bak"
    printf '%s\n' "${repo}"
}

hook_input() {
    printf '{"session_id": "%s", "hook_event_name": "SessionStart", "source": "%s"}' "$1" "$2"
}

test_bootstrap_registers_hook_and_layout() {
    local repo
    repo="$(new_data_repo)"
    "${SCRIPTS_DIR}/bootstrap.sh" --target "${repo}" 2>/dev/null
    assert_contains "$(cat "${repo}/.claude/settings.json")" "agent-core/scripts/core-context.sh"
    assert_contains "$(cat "${repo}/cores/budget.md")" "Weekly units: 60"
    assert_contains "$(cat "${repo}/.gitattributes")" "board/*.md merge=union"
    assert_contains "$(cat "${repo}/.sync-paths")" "cores"
    assert_contains "$(cat "${repo}/CLAUDE.md")" "<!-- agent-core:start -->"
    [[ -x "${repo}/.claude/skills/agent-core/scripts/core-context.sh" ]] || fail "skill not installed"
}

test_bootstrap_is_idempotent_and_keeps_other_hooks() {
    local repo settings
    repo="$(new_data_repo)"
    mkdir -p "${repo}/.claude"
    printf '{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"other.sh"}]}]},"model":"x"}\n' > "${repo}/.claude/settings.json"
    "${SCRIPTS_DIR}/bootstrap.sh" --target "${repo}" 2>/dev/null
    "${SCRIPTS_DIR}/bootstrap.sh" --target "${repo}" 2>/dev/null
    settings="$(cat "${repo}/.claude/settings.json")"
    assert_contains "${settings}" "other.sh"
    assert_contains "${settings}" '"model": "x"'
    [[ "$(grep -c 'core-context.sh' <<<"${settings}")" == "1" ]] || fail "hook registered twice"
    [[ "$(grep -c 'agent-core:start' "${repo}/CLAUDE.md")" == "1" ]] || fail "CLAUDE.md block duplicated"
    [[ "$(grep -c 'board/\*.md merge=union' "${repo}/.gitattributes")" == "1" ]] || fail "attributes duplicated"
}

test_core_new_requires_user_directive() {
    local repo
    repo="$(new_core_repo)"
    if "${SCRIPTS_DIR}/core-new.sh" --root "${repo}" --name gamma --title "Gamma" --directive "  " 2>/dev/null; then
        fail "core created without a directive"
    fi
    [[ ! -e "${repo}/cores/gamma.md" ]] || fail "core file written despite refusal"
}

test_core_new_records_directive_and_zero_share() {
    local repo core
    repo="$(new_core_repo)"
    "${SCRIPTS_DIR}/core-new.sh" --root "${repo}" --name gamma --title "Gamma helper" \
        --directive 'the user said "add a gamma core"' 2>/dev/null
    core="$(cat "${repo}/cores/gamma.md")"
    assert_contains "${core}" "# Core: Gamma helper (\`gamma\`)"
    assert_contains "${core}" "user directive: \"the user said 'add a gamma core'\""
    assert_contains "$(cat "${repo}/cores/budget.md")" "- gamma: 0% (new; user to set)"
}

test_core_new_refuses_existing_and_bad_names() {
    local repo
    repo="$(new_core_repo)"
    if "${SCRIPTS_DIR}/core-new.sh" --root "${repo}" --name alpha --title "A" --directive "x" 2>/dev/null; then
        fail "overwrote an existing core"
    fi
    if "${SCRIPTS_DIR}/core-new.sh" --root "${repo}" --name "Bad Name" --title "B" --directive "x" 2>/dev/null; then
        fail "accepted an invalid core name"
    fi
}

test_context_prints_bound_core_after_compaction() {
    local repo output
    repo="$(new_core_repo)"
    "${SCRIPTS_DIR}/core-bind.sh" --root "${repo}" --core alpha --session sess-1 2>/dev/null
    "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --week "${TEST_WEEK}" --from beta --to alpha --kind request "need numbers" 2>/dev/null
    output="$(hook_input sess-1 compact | "${SCRIPTS_DIR}/core-context.sh" --root "${repo}")"
    assert_contains "${output}" "session start: compact; hook session id: sess-1"
    assert_contains "${output}" "You are the 'alpha' agent core"
    assert_contains "${output}" "# Core: Alpha (\`alpha\`)"
    assert_contains "${output}" "- alpha: 50%"
    assert_not_contains "${output}" "# Core: Beta"
}

test_context_latest_binding_wins() {
    local repo output
    repo="$(new_core_repo)"
    "${SCRIPTS_DIR}/core-bind.sh" --root "${repo}" --core alpha --session sess-1 2>/dev/null
    "${SCRIPTS_DIR}/core-bind.sh" --root "${repo}" --core beta --session sess-1 2>/dev/null
    output="$(hook_input sess-1 resume | "${SCRIPTS_DIR}/core-context.sh" --root "${repo}")"
    assert_contains "${output}" "You are the 'beta' agent core"
}

test_context_unbound_session_lists_cores_and_bind_command() {
    local repo output
    repo="$(new_core_repo)"
    output="$(hook_input sess-9 startup | "${SCRIPTS_DIR}/core-context.sh" --root "${repo}")"
    assert_contains "${output}" "No agent core is bound to this session. Cores in this repo: alpha beta"
    assert_contains "${output}" "core-bind.sh --core <name> --session sess-9"
    assert_not_contains "${output}" "budget"
}

test_context_is_silent_without_cores_dir() {
    local repo output
    repo="$(new_data_repo)"
    output="$(hook_input sess-1 startup | "${SCRIPTS_DIR}/core-context.sh" --root "${repo}")"
    [[ -z "${output}" ]] || fail "expected no output, got: ${output}"
}

test_bind_rejects_unknown_core() {
    local repo
    repo="$(new_core_repo)"
    if "${SCRIPTS_DIR}/core-bind.sh" --root "${repo}" --core nope --session sess-1 2>/dev/null; then
        fail "bound a session to a missing core"
    fi
}

test_board_post_writes_one_parseable_line() {
    local repo board
    repo="$(new_core_repo)"
    printf 'line one\nline two\n' | "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --week "${TEST_WEEK}" \
        --from alpha --to all --kind status 2>/dev/null
    board="$(cat "${repo}/board/${TEST_WEEK}.md")"
    assert_contains "${board}" "# Board — ${TEST_WEEK}"
    assert_contains "${board}" "from:alpha to:all kind:status line one line two"
    [[ "$(grep -c '^- ' <<<"${board}")" == "1" ]] || fail "multi-line message produced several posts"
}

test_board_post_validates_kind_size_and_parties() {
    local repo
    repo="$(new_core_repo)"
    if "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --from alpha --to all --kind cycle "no size" 2>/dev/null; then
        fail "cycle post without size accepted"
    fi
    if "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --from alpha --to all --kind gossip "x" 2>/dev/null; then
        fail "unknown kind accepted"
    fi
    if "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --from all --to alpha --kind status "x" 2>/dev/null; then
        fail "'all' accepted as a sender"
    fi
    if "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --from alpha --to ghost --kind status "x" 2>/dev/null; then
        fail "unknown recipient accepted"
    fi
}

test_board_read_filters_by_recipient_and_kind() {
    local repo output
    repo="$(new_core_repo)"
    "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --week "${TEST_WEEK}" --from alpha --to beta --kind request "for beta" 2>/dev/null
    "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --week "${TEST_WEEK}" --from alpha --to all --kind status "for all" 2>/dev/null
    "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --week "${TEST_WEEK}" --from beta --to human --kind ask-human "for you" 2>/dev/null
    output="$("${SCRIPTS_DIR}/board-read.sh" --root "${repo}" --week "${TEST_WEEK}" --to beta)"
    assert_contains "${output}" "for beta"
    assert_contains "${output}" "for all"
    assert_not_contains "${output}" "for you"
    output="$("${SCRIPTS_DIR}/board-read.sh" --root "${repo}" --week "${TEST_WEEK}" --kind ask-human)"
    assert_contains "${output}" "for you"
    assert_not_contains "${output}" "for all"
}

test_budget_report_counts_cycle_units_per_core() {
    local repo report
    repo="$(new_core_repo)"
    "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --week "${TEST_WEEK}" --from alpha --to all --kind cycle --size l "big" 2>/dev/null
    "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --week "${TEST_WEEK}" --from alpha --to all --kind cycle --size m "mid" 2>/dev/null
    "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --week "${TEST_WEEK}" --from beta --to all --kind cycle --size s "small" 2>/dev/null
    report="$("${SCRIPTS_DIR}/budget-report.sh" --root "${repo}" --week "${TEST_WEEK}" 2>/dev/null)"
    assert_contains "${report}" "Budget ${TEST_WEEK}: 60 units/week"
    assert_contains "${report}" "alpha            share  50%  used  11/30  units   2 cycles  ok"
    assert_contains "${report}" "beta             share  50%  used   1/30  units   1 cycles  ok"
}

test_budget_report_flags_overspend_for_one_core() {
    local repo report
    repo="$(new_core_repo)"
    local i
    for i in 1 2 3 4; do
        "${SCRIPTS_DIR}/board-post.sh" --root "${repo}" --week "${TEST_WEEK}" --from beta --to all --kind cycle --size l "run ${i}" 2>/dev/null
    done
    report="$("${SCRIPTS_DIR}/budget-report.sh" --root "${repo}" --week "${TEST_WEEK}" --core beta 2>/dev/null)"
    assert_contains "${report}" "used  32/30  units   4 cycles  OVER"
    assert_not_contains "${report}" "alpha"
}

test_budget_report_warns_when_shares_do_not_total_100() {
    local repo warnings
    repo="$(new_core_repo)"
    sed -i.bak 's/^- beta: 50%/- beta: 30%/' "${repo}/cores/budget.md"
    warnings="$("${SCRIPTS_DIR}/budget-report.sh" --root "${repo}" --week "${TEST_WEEK}" 2>&1 >/dev/null)"
    assert_contains "${warnings}" "shares total 80%"
}

test_core_check_passes_template_and_catches_problems() {
    local repo output
    repo="$(new_core_repo)"
    "${SCRIPTS_DIR}/core-check.sh" --root "${repo}" >/dev/null || fail "fresh cores failed the check"
    sed -i.bak '/^## Permissions/d' "${repo}/cores/alpha.md"
    printf -- '- not dated\n' >> "${repo}/cores/alpha.md"
    if output="$("${SCRIPTS_DIR}/core-check.sh" --root "${repo}" --core alpha 2>&1)"; then
        fail "broken core passed the check"
    fi
    assert_contains "${output}" "missing section ## Permissions"
    assert_contains "${output}" "undated changelog line: - not dated"
}

test_core_check_flags_overgrown_state() {
    local repo output i
    repo="$(new_core_repo)"
    for i in $(seq 1 31); do
        sed -i.bak "s/^## Changelog/- state line ${i}\n\n## Changelog/" "${repo}/cores/beta.md"
    done
    if output="$("${SCRIPTS_DIR}/core-check.sh" --root "${repo}" --core beta 2>&1)"; then
        fail "overgrown State passed"
    fi
    assert_contains "${output}" "State has 32 lines (max 30)"
}
