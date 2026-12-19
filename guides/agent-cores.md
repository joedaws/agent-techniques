# Agent cores

Standing agents that each run in one long-lived cloud session and keep their
direction across many compactions. Operational rules: the
[`agent-core` skill](../skills/agent-core/SKILL.md). This guide covers the
design, setup, and how to grow cores over time.

## The problem

A long-running session (auto-compaction on) slowly loses its role: each
summary keeps less of the original instructions, and after a few weeks the
session is "a helpful assistant" again. Several such sessions also compete
for one account's usage limits without knowing about each other.

## The design

| Need | Mechanism |
|---|---|
| Keep each session on course | A **core file** `cores/<name>.md` re-printed by a SessionStart hook on startup, resume and after every compaction. |
| Know which session is which core | `cores/.bindings` maps the hook's session id to a core; `core-bind.sh` writes it. |
| Let a core adapt | The core edits its own Cadence, Practices and State, logging each change; the user owns Mission, Scope, Sources and Permissions. |
| Stop core files growing | Hard caps (150 lines; State 25, Practices 15, Changelog 10) checked by `core-check.sh`, warned about by the hook, enforced by sync; old Changelog entries move to `cores/history/`. |
| Stop core sprawl | Cores may spawn subagents, but `core-new.sh` refuses to run without a quoted user directive. |
| Share the token budget | `cores/budget.md`: a weekly unit cap and a share per core; every cycle is logged on the board with a size; `budget-report.sh` shows spend vs allowance. |
| Work independently | Each core runs an assessment **cycle** on a cadence that suits its domain, searching only its allowed Sources. |
| Talk to each other and the user | A weekly **message board** `board/<YYYY-Www>.md`, one line per post, union-merged so concurrent sessions never conflict. |
| Keep the human in charge | No external writes (applying, posting, emailing) unless the core's Permissions list it; otherwise draft and `ask-human`. |

### Why a hook and not CLAUDE.md alone

CLAUDE.md is shared by every session in the repo, so it cannot say *which*
role a session plays; and its content is not refreshed in a way the session
notices after compaction. The SessionStart hook runs with `source: compact`
right after each compaction and its stdout lands in the fresh context, so
the role and the latest state come back exactly when memory was lost.

### Why units and not tokens

Sessions cannot read the plan's usage meter. A coarse, honest proxy (s/m/l
cycles) that every core logs the same way is enough to keep the ratio near
the intended split and to show the user where spend goes. Tune
`Weekly units` once you see how far a week of cycles goes on your plan.

### Rejected alternatives

- **One session doing everything** — the weekly companion grew job search,
  social and side projects; context and budget went to whatever was loudest.
- **A core per project** — most efforts are one-off; an ordinary session or
  subagent is cheaper. Cores are for standing areas of responsibility.
- **Cores messaging each other directly** (`send_message`) — wakes a session
  and spends its budget on every message; the board is read on the core's own
  cadence and leaves an audit trail in git.

## Setup

1. From a session in this repo, with the data repo cloned next to it:

   ```bash
   skills/agent-core/scripts/bootstrap.sh --target ../<data-repo>
   skills/weekly-companion/scripts/bootstrap.sh --target ../<data-repo>   # if used
   ```

2. Create each core with the user's directive (`core-new.sh`), fill in its
   user-owned sections, and set shares in `cores/budget.md`.
3. Start one cloud session per core on the data repo, in an environment whose
   network allows that core's Sources. Kickoff message:

   > You are the `<name>` agent core. Use the agent-core skill: bind this
   > session to `<name>`, read your core file, then propose scheduled tasks
   > for your cadence. You may push to `main` in this repo for this session.

4. Approve the scheduled tasks it proposes; it records their ids in its core
   file's Cadence section.

## Updating cores over time

Cores should get better, not longer. The caps are enforced (see the skill's
"Keeping the core file small"), so growth has to come out of something.

- **Weekly**, each core prunes its own State and Practices (the chief of
  staff's Friday review is a good moment to ask every core to do this).
- **When you correct a core twice on the same thing**, it should turn the
  correction into a Practice and log it.
- **When a core's Sources or Permissions are wrong**, it posts `ask-human`;
  you edit those sections (or tell it to), so its reach only grows when you
  decide.
- **Rebalance the budget** from `budget-report.sh` history, not from how
  busy a core feels. Change shares in `cores/budget.md`; they must total 100%.
- **Retire a core** by setting its share to 0%, removing its scheduled
  tasks, archiving its session, and moving any standing duties to another
  core's Scope. Keep the file for history, with a Changelog line.
- **Read the Changelogs** now and then: they are the record of how each core
  has reinterpreted its job, and the place to catch drift early.
