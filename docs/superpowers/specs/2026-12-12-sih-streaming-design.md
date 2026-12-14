# sih: live output while it works (design)

Date: 2026-12-12. Project: `agent-foundry/self-improving-harness`. Status: **approved by owner 2026-12-12 ("lgtm"); built on `feat/sih-streaming`**. Changes made after the final review are listed at the end.

## Why
- Owner: sih prints everything as finished blocks. Claude Code shows tokens and text appearing while it works, so you feel something is going on.
- Today: each model reply, each command result arrives whole. The screen is silent while the model thinks (about 3 s to the first sign on a one-line task, much longer on real ones) and while a command runs.

## Chosen: option C
Status line + streamed model text + command output while it runs. (Options A status line only and B status line + text were offered; owner picked C.)

## What the user sees
```text
> fix the failing test
│ I'll look at the test first, then the code it calls. The fix is          <- reply text appears as it is written,
│ probably in the add function.                                              every line starts with the bar
┌──────────────────────────── bash ─────────────┐                           <- the call, when its arguments are complete
│ pytest -q                                      │
└────────────────────────────────────────────────┘
│ ..F                                                                       <- command output while it runs
│ 1 failed, 2 passed in 3.2s
sih: exit 1 · 3.2 s
⠹ running bash · 8 s · ~340 tokens                                          <- status line, always the last line
```
- The status line says what is happening (`thinking`, `writing`, `running bash`), seconds so far, and an estimated token count. The real numbers still come on the existing `used:` line at the end of the turn.
- `/goal` rounds and planning look the same: they share the turn display.

## Findings from the spike (real model, 2026-12-12, about 1 cent)
- ADK `StreamingMode.SSE` + LiteLLM + OpenRouter streams this model: many partial events, then one final event with everything.
- Partial events carry **thought** chunks and **text** chunks. Partial tool-call events carry **empty arguments** until the final event, so a long command being written cannot be shown early; only "writing a call" and the clock.
- **Usage (tokens) arrives only on the final event.** Live token numbers must be estimated (characters / 4) and are shown with `~`.
- First sign of life after 3.3 s; a short reply then arrives within 0.3 s. So streaming text mostly helps on longer replies; the thought chunks and the clock are what fill the silence.
- Unchanged: the tool call and its result still arrive as whole events; the final event repeats the text, so the display must not print it twice.

## Goals
- Something on screen moves at least every 0.25 s while a turn runs, in chat and in `/goal`.
- Model text appears as written; command and Python output appear while the command runs.
- The trace, the meter and the goal runner see exactly what they see today (final events only).

## Non-goals
- Showing the model's thinking text (only that it thinks, and how much). My call; a flag can add it later.
- Exact live token counts, and streaming a command's arguments.
- A non-terminal front end.

## Anti-goals (failure even if it works)
- Streamed model text or command output able to look like a harness line. Every line, wrapped ones too, starts with `│ `; only the harness writes `sih: ` lines.
- Output flooding the screen: streamed output is capped on screen at 10,000 characters per command (the agent still gets up to 20,000), then one line says the rest is not shown.
- A broken terminal after Ctrl+C or an error (status line left behind, cursor lost).
- Any change to what is stored, counted or checked.

## Approaches considered
| Option | Trade-off | Outcome |
|---|---|---|
| A. Status line only | small; no text | offered |
| B. A + streamed text | the Claude-like feel; commands still silent | offered |
| **C. B + command progress** | needs a change in the sandbox runner | **owner chose** |

How progress reaches the screen (inside C):
| Option | Trade-off | Outcome |
|---|---|---|
| Queue + a task that reads ADK events | tool progress joins the step stream | rejected: moves where cancellation lands; Ctrl+C and sandbox pausing are delicate |
| **Tool calls a plain callback** | chat sets `on_output`; the tool pushes chunks to it on the same event loop; no new task | **my pick** |

## Design

Dependency direction unchanged: `chat` -> `agent` -> `tools` -> `sandbox`. Callbacks are plain callables passed down, so lower layers never import `chat`.

```text
src/harness/
├── agent/session.py        # RunConfig(streaming_mode=SSE); _steps turns partial events into "delta" steps
├── tools/bash, python      # make_bash(container, on_output) / make_python(...): chunks go to on_output
├── sandbox/
│   ├── guest/runner.py     # shell/serve send {"chunk": text} lines while the command runs
│   ├── shell.py, interpreter.py   # read chunks until the final reply, call on_output
└── chat/live/              # new package
    ├── bar.py              # BarWriter: wraps text, every line starts with "│ "
    └── view.py             # LiveView: status line + partial line, one rich Live
```

- **Step kinds.** New `Step("delta", "text" | "thought" | "call", {"text": chunk})`, produced only from partial events. Final events become the same steps as today. Everything that consumes steps ignores `delta` except the live view (meter, trace, goal runner need no change; the trace gets no deltas).
- **Not printed twice.** The live view remembers that text of this reply was streamed; the final `text` step then closes the bar block and prints nothing more.
- **BarWriter** (the unit that keeps the safety rule): takes text, applies `visible()` (no control characters), wraps at the terminal width minus 2 using cell width, and hands back finished lines, each with `│ `, plus the unfinished line. Tested alone.
- **LiveView**: one `rich.Live` (transient, about 8 refreshes a second) showing the unfinished line and the status line. Finished lines are printed above it. Before any box or `sih:` line is printed, the unfinished line is flushed. Always stopped in a `finally`, so Ctrl+C or an error leaves the terminal clean. Elapsed time is computed at refresh, so it ticks while nothing arrives.
- **Status text.** `thinking` (thought deltas), `writing` (text or call deltas), `running <tool>` (between the final call and its result). Tokens: characters of thought and text deltas of this turn / 4, shown `~N tokens`.
- **Command output.**
  - `runner.py shell`: replaces the single `process.wait` with a loop that every 0.2 s reads new bytes from its capture file and sends `{"chunk": "..."}` (incremental UTF-8 decode); the final reply is unchanged, so old behaviour and limits stay.
  - `runner.py serve` (Python): the same tail runs in a thread that is stopped and joined before the final reply is sent.
  - `shell.py` and `interpreter.py`: read replies in a loop while they carry `chunk`, passing each to `on_output`; the existing timeouts apply to the whole wait.
  - After streamed output, the result box is not repeated; one `sih:` line closes it: `exit code N` (or `done` for Python), so the end of the output is marked.
- **No streaming terminal** (pipe, test): rich prints plain finished lines; no animation. Same code path.
- **Docs and gap table:** a new row in `docs/components.md`, README section.

## Constraints
- ADK 2.15.0, LiteLLM 1.110.2 (the spike used these); Windows terminal and Docker Linux guest.
- Simple code, closed for modification: a new streamed tool is a callback parameter, not a change to the view. Standing rules from the owner apply.
- All docs first in `agent-home/docs`; copied into the repo after the work is done.

## Left to the builder
- Exact refresh rate, spinner style, wording of the status line.
- The token estimate constant (4 characters per token) can be tuned from a trace.
- Whether `view.py` should be split once it grows.

## Verification
- Unit: `BarWriter` (wrapping, wide characters, control characters, a line that starts with `sih: `), `_steps` on partial events (text, thought, call, final), `LiveView` with a fake console, the runner chunk loop with a scripted process.
- Docker: a command that prints over time arrives in several chunks before the exit; 10,000-character screen cap; Ctrl+C mid-command leaves a clean terminal.
- Real run: one chat turn and one `/goal` with the real model; the screen shows text and the clock moving; the trace and the `used:` line are unchanged.

## Changes after the final review (2026-12-12)
- Screen cap is 10,000 characters, not 20,000: the runner already stops at the tool limit of 20,000, so a cap at the same number could never show its "not shown" line.
- A closing `sih:` line (`exit code N` / `done`, no time) always follows streamed output.
- Bash commands run with `PYTHONUNBUFFERED=1`, so a Python program run from bash streams (otherwise it prints only when it exits). Side effect: stdout and stderr of such programs interleave in true order in what the agent sees.
- `os.fork()` DeprecationWarning from the Tail thread is silenced in `serve`.
