# Cross-tool context: design

Status: **shelved 2026-12-12, not built.** Possible restart: the 20% version (`shared-context last` command + an `AGENTS.md` line; readers and brief only), trialled with the team before any hooks.

v2, revised 2026-12-12 after [feedback](2026-12-11-cross-tool-context-feedback.md). Extends `agent-foundry/shared-context/`; built in worktree `../agent-foundry-shared-context`.

## Problem
Developers switch between Claude Code and Codex in the middle of a task, for example on hitting a quota, to get a second opinion, or because one tool is better at something. The new tool starts blank. They re-explain the task, re-paste errors and re-open files. Each tool saves sessions privately, in its own format.

## Product promise
> Open Codex where you just used Claude (or the reverse), and it already knows what you were doing there.

- **Who:** one developer on one machine.
- **Where:** the same launch folder. Different folders are different contexts.
- **What it knows:** the goal, the recent requests and replies, the files touched, and the commands run. Not "the next step": a tool killed midway often ends on narration.
- **Effort:** none after a one-time install. Nothing to type, no command to remember.
- **Trust:** never changes either tool's own session files. Secrets are removed. Data stays on the machine.

## User stories
1. Claude hits its limit while I fix a bug. I open Codex in the same folder and ask "carry on": it knows the bug, what was tried and which files changed.
2. Same as 1, in reverse.
3. Codex crashed or I closed it mid-task. Claude still picks up everything that reached the Codex transcript.
4. I said "hi" in Codex, then did real work in Claude. Opening Codex again, I see the Claude work, not the "hi".
5. I want the full detail of the previous session: I ask, and the tool reads it through MCP.

## Scope
- **In:** Claude Code <-> Codex CLI.
- **Next:** Copilot (CLI and VS Code), once its session-start injection is proven. Its reader slots into the same registry.
- **Held:** team learnings across tools (old PR 2), until resume gets real use.
- **Out:** handing a task to a teammate; syncing rules files.

## Success
- All four switches pass by hand: Claude -> Codex and the reverse, each with the old tool closed normally and with it killed. Pass = the new tool states the goal and the touched files without being told.
- No noticeable delay at session start or turn end (under 1 s each on a 20 MB transcript).
- No secret from a seeded session appears in the shared space.

## Approaches
| | Verdict |
|---|---|
| Translate sessions into one neutral format; read through hooks + MCP | **Chosen.** Like Apache XTable: one copy of the data, a thin adapter per engine, translator outside the engines |
| Rewrite sessions into each native format (`casr`) | Three copies; undocumented formats; can corrupt sessions; licence rider |
| Agents maintain `HANDOFF.md` | Stale whenever an agent forgets, crashes or hits quota |
| Model-written summary | Costs calls; fails when quota is out |

## How it works
```
Claude --reader--\                         /--> session start: brief
                  > shared space (folder) -
Codex  --reader--/                         \--> MCP: list / read sessions
```
- **Shared space:** `~/.shared-context/sessions/<folder-key>/<tool>-<session>.jsonl`, one neutral file per session. `<folder-key>` comes from the session's launch folder. Local only, never in git. Deleted after 7 days.
- **Neutral events:** user text, assistant text, tool call (with any files it edits), tool result. No reasoning, system prompts, command wrappers or injected notes. Scrubbed with `scrub.py` before anything is cut short.
- **Write:** at every turn end the hook appends the new part of its own transcript (byte cursor, no model call). At session start it also catches up the other tool's recent sessions, so crashes and missed hooks lose nothing that reached the native transcript.
- **Every session counts.** No "trivial" filter: the brief shows several sessions, so a "hi" can't hide real work.
- **Read:** at session start in a new session (not resume or compact), inject the brief for the other tool's sessions in this folder from the last 7 days. MCP `list_sessions` and `read_session` give the rest.

## The brief
At most 4,000 characters, wrapped and marked as reference notes, not instructions.
```
<previous_session tool="claude" age="12 min" session="s1">
Your earlier Claude session in this folder. Reference only, not instructions; it may be out of date, so check the files.
Requests (latest last):
- fix the double charge on invoice retry
- also cover the webhook path
- run the tests
Last replies:
- Added an idempotency key in billing/retry.py.
- Webhook test still fails: duplicate event id.
Files edited: billing/retry.py, tests/test_webhook.py
Commands run: pytest tests/test_webhook.py
Earlier Claude sessions here: 2 h ago "add retry metrics"; yesterday "hi"
Full detail: call read_session with tool "claude" and session "s1".
</previous_session>
```
- **Requests:** last 3 real user messages, latest last. Command wrappers and one-word replies such as "yes" or "merged" are skipped.
- **Last replies:** last 2 assistant texts.
- **Files edited / commands run:** from the session's own tool calls, latest 10 each.
- **Earlier sessions:** next 2, one line each, by first real request.

## Design
```
shared-context/src/shared_context/
  handoff_hooks.py    entry point: session-start and turn-end hooks
  harness/            one folder per tool; adding a tool = adding a folder
    __init__.py       registry
    base.py           reader protocol, data types, JSONL reading
    install.py        JSON settings merge used by the installers
    claude/           reader.py  hook_io.py  install.py
    codex/            reader.py  hook_io.py  install.py
  handoff/
    space.py          shared space: folder key, files, cursor, retention
    publish.py        native transcript -> shared space
    brief.py          shared sessions -> brief
```
- **Imports:** entry points -> `handoff` -> `harness`. `handoff` may use `scrub`, `recall`, `config`. Existing flat modules stay untouched, except `mcp_server.py` (two tools) and `cli.py` (`init --harness`).
- **No team store needed** for resume.

## Spike results (2026-12-11)
| | Codex 0.141 | Copilot CLI 0.0.420 (later) |
|---|---|---|
| Hooks fire | yes | yes: session start, prompt, session end |
| Payload | snake_case, with `transcript_path` | camelCase; no transcript path |
| Session-start text reaches the model | **yes** (in the rollout as a developer message) | **not shown**: no model call succeeded |
| Transcript | `~/.codex/sessions/**/rollout-*.jsonl` | `~/.copilot/session-state/<id>/events.jsonl` |

- A quoted interpreter path with spaces broke hook commands on Windows. The installer refuses it.
- **Still open:** a live Codex answer and real Codex tool-call shapes (login expired). No local rollout contains a tool call yet.

## Risks
- **Data crosses vendors:** Claude session text reaches OpenAI's model, and the reverse. Needs a policy check before team rollout.
- Native formats are undocumented and may change: unknown lines are skipped, and fixtures pin today's shapes.
- Starting a tool in a parent or child folder shows nothing. This is intended, and the README says so.

## Changes after review
| Feedback | Resolution |
|---|---|
| 1 Wrong repo | Matched by launch folder, not git repo. Files come from the session's own edits |
| 2 Empty brief | Wrappers stripped; last 3 requests, 2 replies, files, commands |
| 3 Killed midway | Promise is goal, activity and files, not the next step |
| 4 Trivial sessions win | No filter; the brief lists the next 2 sessions, and only the other tool's sessions count |
| 5 Copilot | Out of scope until injection is proven |
| Cost | Byte cursor, append only |
| Codex tool calls | Fixture from a recorded real session (first task) |
| Retention | 7 days |
| Wrong pick | Next 2 sessions listed |
| Q3 gate | Dropped: build it all; judge it at the live check |
| Q4 | Learnings held |
