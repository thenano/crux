---
name: review
description: Crux review pass before push: bugs, dead code, DRY, patterns, rules, security. Run after each feature and whenever asked for a review/clean-code/refactor pass.
---

Rules live in CLAUDE.md (all sections) + PLAN.md. Read them now; they win over this file.

Scope: `git diff origin/main..HEAD` + uncommitted. Include other sessions' commits. Read touched files whole, not just hunks.

Check each change for:
- Bugs: logic, edge cases (empty, nil, crag/rest days, editing saved setup, migration of stored data). Silent loss = bug (work placed but never run/reported, input dropped).
- Rules: every bullet in CLAUDE.md Design/Code/Tests/Security & data. New control → UsageEvent. Tokens only. SF Symbols. Dynamic Type/VoiceOver.
- Dead code: unused members, members only tests use, stale doc comments, leftovers.
- DRY: repeated logic/strings/lists → one shared helper or static. Prefer existing helpers (grep first).
- Patterns: CLAUDE.md › Code list; layer deps inward; small units.
- Claims: research-backed or labelled assumption in doc comment.
- Security (data/AI/network/storage/logging touched): check each CLAUDE.md › Security & data bullet against the diff; health/pain/cycle text must not reach logs, UsageEvent, AI prompts or network without the user's tap; AI output through decode → validation → user applies; links https-only. Then run built-in `/security-review` via subagent, pasting CLAUDE.md › Security & data into its prompt (its default exclusions skip these).

Fix:
- Bug → failing test first.
- One finding per commit unless trivial; one-line lowercase-verb messages.
- Then `scripts/check.sh` > file (CLAUDE.md › Tests). 100% coverage; uncovered closures/autoclosures → restructure, not exclude.
- UI changed → build, launch, screenshot in simulator.
- PLAN.md: update status/decisions changed by the work.

Report terse: findings fixed (with commit), findings left + why, not verified. No push unless asked.
