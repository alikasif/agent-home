# Cross-tool context: design feedback

Reviewed 2026-12-12. Covers the [spec](2026-12-11-cross-tool-context-design.md) and [plan](../plans/2026-12-11-cross-tool-resume.md). Neither has been changed yet.

## Verdict
Sound architecture, but don't build as written. Session matching and the brief's content fail on real sessions.

**Evidence:** the spec's rules were checked against the 26 top-level Claude transcripts on this machine, plus 3 Codex and 7 Copilot sessions. Edits were counted from Edit/Write calls under `D:\GitHub`; changes made through shell commands are not counted.

## Keep
- One neutral format, with a thin reader per tool.
- Never write to a tool's own session files.
- Scrub before truncating.
- Publish at session start too, so a crash loses little.

## Must fix
| # | Problem | Evidence | Fix | Status |
|---|---|---|---|---|
| 1 | **Wrong repo.** Sessions are filed by `cwd`, but work often happens in another repo. `git status` then reads the wrong repo too. | 4 of 8 editing sessions mostly edited a repo other than their `cwd`, including the two largest (`e6cd3051`, `37bc0292`). | File under every repo edited, plus `cwd`. Use each edited worktree's branch. List files from the session's own edits. | Agreed |
| 2 | **Empty brief.** "Goal" is the first user text. | In 17 of 26 sessions it is a command wrapper with no task, "hi", or a title-generation prompt. "Latest request" is often "merged" or "yes". | Strip command wrappers. Use the last 3 real requests, last 2 replies, recent tool calls and edited files. No model call. | Agreed |
| 3 | **"Killed midway" fails.** The last reply is then usually narration. | The review session's own last reply was "Checking the spec's claims...". | Promise "goal, recent activity, files", not "last decision and next step". Update Acceptance to match. | Agreed |
| 4 | **Trivial sessions win.** A "hi" session hides the real one. In the new tool, it also suppresses the brief through the same-tool rule. | 4 of 26 sessions open with "hi"; a greeting back is enough to count as valid. | Never save trivial sessions to the shared space. Native files stay untouched. | Agreed; threshold open (Q1) |
| 5 | **Copilot acceptance contradicts its fallback.** With MCP only, it cannot pass "without being told". | Injection is unproven, and is only tested in Task 7. | Leave Copilot out for now. | Agreed, through scope |

## Scope
- **Agreed:** Claude <-> Codex only. Local use of the others is thin: 1 non-spike Codex session and 4 for Copilot.
- Add Copilot once its session-start injection is proven.

## Should fix
Proposed, not yet confirmed.
- **Cost:** every turn re-reads the whole transcript; parsing and scrubbing took about 2 s at 20 MB. Read only new lines, using a byte cursor.
- **Codex tool calls:** none of the 3 local rollouts contains one, so the mapping is untested here. Record a real session and build the fixture from it, redacted.
- **Retention:** the shared copies are never deleted. Delete them after 7 days, matching the brief's age limit.
- **Wrong pick:** list the next 2 candidate sessions as one-liners in the brief.

## Open questions
1. **What is trivial?** Recommended: no tool call *and* fewer than 3 real exchanges, rechecked every turn. A very short chat with no tool calls is lost.
2. **Session that edited several repos?** Recommended: show it in each, listing that repo's files first and naming the others.
3. **Prove it before building hooks?** Recommended: build the readers and brief, then read 10 briefs from real sessions. Start hooks only if at least 8 are useful. Move the live Codex check to the start.
4. **Hold PR 2 (team learnings)?** Recommended: yes, until resume gets real use.

## Next actions
- **User:** answer the open questions; run `codex login`.
- **Then:** revise the spec and plan. No code before that.
