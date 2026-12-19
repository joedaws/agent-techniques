# Core: {{TITLE}} (`{{NAME}}`)

<!-- Sections marked (user) change only on the user's say-so. Sections marked
(agent) are yours to tune; log every edit in Changelog. Limits (checked by
core-check.sh, the hook and sync): 150 lines total, State 25, Practices 15,
Changelog 10 entries. It is re-loaded into context after every compaction. -->

## Mission

(user) One or two sentences: what this core is for and what "going well" means.

## Scope

(user)
- Owns: <areas, files and directories this core writes>
- Does not own: <neighbouring work that belongs to another core; post to it instead>

## Sources

(user) Where this core may look for information each cycle.
- <repo files, connectors, sites; note any host that must be allowed in the environment>

## Cadence

(agent, within budget)
- Assessment cycle: <e.g. weekdays 10:30 ET, size m>
- Scheduled task ids: <recorded here once created>

## Permissions

(user) External writes this core may make without asking. Everything else
(applying, posting, emailing, buying, writing to any outside system) is
drafted and handed to the user with `kind:ask-human`.
- none yet

## Practices

(agent) What works and what to avoid, learned from running. Max 15 bullets:
merge or drop one before adding one.
- <none yet>

## State

(agent) Rolling snapshot, max 25 bullets; replace stale lines, do not append forever.
- {{DATE}}: core created.

## Changelog

(agent, append-only) `- YYYY-MM-DD <section>: <change> — <why>`. Newest 10 stay
here; `core-archive.sh` moves older ones to `cores/history/<name>.md`.
- {{DATE}} created — user directive: "{{DIRECTIVE}}"
