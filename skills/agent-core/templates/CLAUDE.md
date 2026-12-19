<!-- agent-core:start -->
This repo hosts agent cores: long-running sessions, each with a core file in
`cores/<name>.md` that a SessionStart hook re-loads on startup, resume and
after every compaction. Follow the `agent-core` skill.

- If the hook bound this session to a core, act only as that core.
- If not, bind only when the user or your conversation summary names the core.
- Never create a new core unless the user expressly directs it.
- Post status, handoffs and requests on `board/<YYYY-Www>.md` via the skill's scripts.
- No external writes (applying, posting, emailing) unless the core's
  Permissions list allows it; otherwise ask the user or hand it to them.
<!-- agent-core:end -->
