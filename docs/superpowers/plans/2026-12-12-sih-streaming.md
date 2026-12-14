# sih live output: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** While a turn runs, sih shows a status line (what, seconds, estimated tokens), the model's text as it is written, and a command's output as it runs.

**Architecture:** ADK streaming mode makes partial events; `_steps` turns them into display-only `delta` steps. The in-sandbox runner tails the command's capture file and sends `{"chunk": text}` lines before its final reply. The host passes each chunk to a plain `on_output` callback that the entry point (`cli.py`) gives to the sessions; that callback is `LiveView.output`. `LiveView` (one `rich.Live`) shows the unfinished line and the status line; `BarWriter` turns text into lines that all start with `│ `.

**Tech Stack:** Python 3.13, google-adk 2.15.0 (`StreamingMode.SSE`), rich, Docker sandbox.

**Spec:** `D:\GitHub\agent-home\docs\superpowers\specs\2026-12-12-sih-streaming-design.md` (read it first; it holds the screen sketch and the spike findings).

Project root: `self-improving-harness/` (the worktree `D:\GitHub\agent-foundry-sih-stream`, branch `feat/sih-streaming`). Run tests from there: `uv run pytest -q -m "not docker and not live"`; Docker tests: `uv run pytest -q -m docker`.

## Global Constraints
- Simple, easy code. No verbose or defensive extras, no checks for impossible cases. Closed for modification, open for extension: a new streamed tool is a callback parameter, not a change to the view.
- Dependency direction (`tests/test_dependencies.py`): `chat` -> `agent`, `trace`, `workspace`, `metering`, `memory`, `goal`; `agent` -> `tools`, ...; `tools` -> `sandbox`; `sandbox` imports no other harness package. Callbacks are plain `Callable[[str], None]`; lower layers never import `chat`. `sandbox/guest/runner.py` stays standalone (stdlib only).
- Every line of model text or command output on screen starts with `BAR = "│ "`, wrapped lines too. Only the harness writes `sih: ` lines.
- Streamed command output is capped on screen at `OUTPUT_CAP = 10_000` characters per command (the runner and tool still go to 20,000; changed after the final review); after that one `sih:` line says the rest is not shown.
- Status line: `<glyph> <label> · <seconds> · ~<N> tokens` (tokens omitted while 0); glyph cycles through ASCII `|/-\`; refresh 8 times a second; tokens estimated as characters of thought and text deltas / `CHARS_PER_TOKEN = 4`.
- The trace, meter and goal runner see only final steps: `delta` steps are never traced or counted.
- Chunks are at most one line of ASCII JSON, `{"chunk": str}`, sent at most every 0.2 s; the final reply is unchanged.
- ADK stays 2.15.0 and LiteLLM 1.110.2. `ruff check`, `ruff format --check` and `pyrefly check` clean. Tests mirror the source tree.
- Never read, print or commit `.env`, traces or provider error text. No push without asking. Commits end with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

## Review Focus
Failure modes the spec implies; each has a test in the task named.
1. A command that prints a lot, or never prints a newline: the cap and the unfinished line (Task 6).
2. Ctrl+C or an error during streamed text or a running command: the status line is gone and the terminal is clean (Tasks 6, 7).
3. Model text with `sih: ...`, rich markup like `[red]` or ANSI escapes: shown literally, after the bar (Tasks 1, 6).
4. A provider that sends no partial events: the final text must still be shown once, in its box (Task 6).
5. Output whose UTF-8 character is split between two chunks (Task 3).

## File structure
```text
src/harness/
├── agent/session.py          # modify: SSE, delta steps
├── sandbox/
│   ├── guest/runner.py       # modify: Tail; shell() and serve() send chunks
│   ├── channel.py            # modify: receive_reply
│   ├── shell.py              # modify: on_output
│   └── interpreter.py        # modify: on_output
├── tools/                    # bash, python, registry: on_output
├── agent/planning.py         # modify: on_output
├── chat/
│   ├── live/                 # new: bar.py, view.py
│   ├── render.py, turn.py, terminal.py, commands/registry.py   # modify
└── cli.py                    # modify: builds the view
tests/                        # mirrors src; new tests/chat/live/
```

---

### Task 1: BarWriter

**Files:**
- Create: `src/harness/chat/live/__init__.py`, `src/harness/chat/live/bar.py`
- Test: `tests/chat/live/__init__.py`, `tests/chat/live/test_bar.py`

**Interfaces:**
- Produces: `BAR = "│ "`; `class BarWriter` with `feed(self, text: str, width: int) -> list[str]` (the lines finished by this text), `partial: str` (property: the unfinished line with its bar, `""` when nothing is pending), `finish(self) -> list[str]` (the unfinished line as a finished one, then nothing pending; `[]` if none).
- Every returned line, bar included, is at most `width - 1` terminal cells wide, so rich never wraps it. A wrapped line breaks after the last space if there is one, else in the word. Wide characters count 2 cells and are never split.
- `harness.workspace.changes.visible` (keep `"\n"`, tab) strips control characters; `\r\n` counts as `\n`; a tab becomes 4 spaces.

- [ ] **Step 1: Write the failing tests** in `tests/chat/live/test_bar.py`:
  - `test_a_finished_line_gets_a_bar_and_the_rest_stays_pending`: `feed("hello\nwor", 40) == ["│ hello"]` and `partial == "│ wor"`; then `feed("ld\n", 40) == ["│ world"]` and `partial == ""`.
  - `test_a_blank_line_keeps_its_bar`: `feed("a\n\nb\n", 40) == ["│ a", "│ ", "│ b"]`.
  - `test_long_text_wraps_after_the_last_space_and_fits`: `feed("aaa bbb ccc ddd\n", 10)`: every line starts with `│ `, `cell_len(line) <= 9`, and the words join back to `aaa bbb ccc ddd`.
  - `test_a_word_longer_than_the_line_is_cut`: width 8, `"x" * 20` yields lines of at most 7 cells, all `x`.
  - `test_wide_characters_count_two_cells_and_are_not_split`: width 8, text of 10 CJK characters: every line at most 7 cells, no line empty after the bar, characters preserved.
  - `test_control_characters_are_removed`: `"\x1b[31mred\x07\r\n"` gives `["│ [31mred"]` (no `\x1b`, `\x07`, `\r`).
  - `test_text_that_looks_like_a_harness_line_still_starts_with_the_bar`: `"x\nsih: ok\n"` gives lines that all start with `│ `.
  - `test_a_tab_is_four_spaces` and `test_finish_returns_the_pending_line_once`: after `feed("abc", 40)`, `finish() == ["│ abc"]`, `finish() == []`, `partial == ""`.
- [ ] **Step 2: Run** `uv run pytest -q tests/chat/live/test_bar.py`: fails (no module).
- [ ] **Step 3: Implement `BarWriter`** in `bar.py`. Keep the pending line as plain text without the bar; add the bar when returning. Use `rich.cells.cell_len` for widths.
- [ ] **Step 4: Run** the tests, ruff, pyrefly: pass. Commit `feat(sih): BarWriter wraps streamed text behind a bar`.

---

### Task 2: Partial events become delta steps

**Files:**
- Modify: `src/harness/agent/session.py` (`_steps`, the `RunConfig`, the `Step` docstring)
- Test: `tests/agent/test_session_stream.py` (new); fix any existing test fake that breaks under streaming

**Interfaces:**
- Produces: `Step("delta", kind, {"text": str})` with `kind` in `"text"`, `"thought"`, `"call"`; from partial events only: `part.thought` -> `"thought"`, a function call -> `"call"` with `{"text": ""}` (its arguments are empty until the final event), other text -> `"text"`. Final events give the same steps as today.
- `ChatSession._run_config = RunConfig(max_llm_calls=..., streaming_mode=StreamingMode.SSE)` (`from google.adk.agents.run_config import RunConfig, StreamingMode`).

- [ ] **Step 1: Write the failing tests** in `tests/agent/test_session_stream.py`:
  - `test_partial_text_is_a_text_delta`: `list(_steps(Event(author="a", partial=True, content=Content(role="model", parts=[Part(text="Hel")]))))` equals `[Step("delta", "text", {"text": "Hel"})]`.
  - `test_partial_thought_is_a_thought_delta` (`Part(text="hm", thought=True)`), `test_partial_call_is_a_call_delta_without_arguments` (`Part(function_call=FunctionCall(name="bash", args={}))` -> `Step("delta", "call", {"text": ""})`).
  - `test_a_final_event_still_gives_its_text_call_and_usage_steps`: a non-partial event with text and usage gives the same `text` and `usage` steps as before.
  - `test_the_session_streams`: `ChatSession(...)._run_config.streaming_mode == StreamingMode.SSE` (build it like the existing session tests do).
  - `test_a_streaming_model_gives_deltas_then_the_final_steps`: a scripted fake model that yields partial responses then a final one (extend `tests/fakes.py` if its fake model only yields whole responses): the steps from `session.send` are `delta` steps, then the `text` step, then `usage`.
- [ ] **Step 2: Run** them: fail.
- [ ] **Step 3: Implement.** In `_steps`, replace `if event.partial: return` with `if event.partial: yield from _deltas(event); return`, and add `_deltas(event) -> Iterator[Step]`. Add `delta` to the `Step` docstring.
- [ ] **Step 4: Run the whole offline suite.** Existing session tests run with ADK's streaming now: fix fakes (not the code) if one breaks, and say which in the report.
- [ ] **Step 5: Commit** `feat(sih): stream model output as delta steps`.

---

### Task 3: The runner sends chunks while a command runs

**Files:**
- Modify: `src/harness/sandbox/guest/runner.py` (`Tail`, `shell`, `serve`)
- Test: `tests/sandbox/guest/test_runner.py` (host-run unit tests of `Tail`), `tests/sandbox/guest/test_runner_container.py` (Docker)

**Interfaces:**
- Produces in `runner.py`: `class Tail` with `__init__(self, path: str, send: Callable[[dict], None], limit: int, interval: float = 0.2)`, `start(self) -> None` (a daemon thread), `stop(self) -> None` (sends what is left, then joins). It opens `path` for reading on its own, remembers its offset, decodes with an incremental UTF-8 decoder (`errors="replace"`), sends `{"chunk": text}` for each non-empty piece, and stops sending once `limit` characters have gone.
- `shell()` and `serve()` start a `Tail` on `/proc/self/fd/<capture fd>` after the capture file exists and stop it before sending the final reply. The final reply keeps its shape and its full capped `output`.

- [ ] **Step 1: Failing unit tests** (host, a temp file, `interval=0.01`):
  - `test_tail_sends_what_the_file_gains`: write `"a\n"`, start, write `"b\n"`, stop: the chunks joined are `"a\nb\n"`.
  - `test_tail_sends_nothing_for_an_empty_file`.
  - `test_tail_stops_at_the_limit`: write 1,000 characters, `limit=100`: the chunks total 100 characters.
  - `test_a_character_split_between_two_reads_is_whole`: write the first byte of `"é".encode()`, wait, write the second: the joined chunks are `"é"`, no replacement character.
  - Docker, in `test_runner_container.py` (follow its helpers): `test_shell_sends_chunks_before_the_reply` runs `echo a; sleep 1; echo b` through `runner.py shell` and sees at least two `chunk` lines before the line that has `"output"`; `test_serve_sends_chunks_before_the_reply` the same for `print("a", flush=True); time.sleep(1); print("b")`; the final `output` is `"a\nb\n"` in both.
- [ ] **Step 2: Run:** unit tests fail. **Step 3: Implement `Tail`, use it in `shell` and `serve`.** `send` is the existing `_send` bound to the reply stream. In `serve`, a forked child must not reply: the thread does not exist there, nothing to add.
- [ ] **Step 4: Run** unit tests, then the Docker runner tests. **Step 5: Commit** `feat(sih): the runner streams a command's output in chunks`.

---

### Task 4: The host reads chunks

**Files:**
- Modify: `src/harness/sandbox/channel.py`, `src/harness/sandbox/shell.py`, `src/harness/sandbox/interpreter.py`
- Test: `tests/sandbox/test_channel.py`, `tests/sandbox/test_shell.py`, `tests/sandbox/test_interpreter.py` (the last two are Docker)

**Interfaces:**
- Produces: `Channel.receive_reply(self, on_output: Callable[[str], None] | None = None) -> dict | None`: reads replies, passes the text of each `{"chunk": str}` to `on_output` (dropping it if none), and returns the first reply that is not a chunk. A chunk whose value is not a string ends it with `None`.
- `run_bash(container, command, *, timeout_s=120, limit=20_000, on_output=None)` and `Interpreter.run(self, code: str, on_output=None)` use `receive_reply(on_output)` where they used `receive()`. The existing timeouts cover the whole wait.

- [ ] **Step 1: Failing tests.**
  - `test_channel.py`, using its fake runner pattern: `test_receive_reply_hands_chunks_to_the_callback_and_returns_the_reply` (two chunk lines then a reply: callback got both texts in order, the reply is returned); `test_receive_reply_without_a_callback_skips_chunks`; `test_a_chunk_that_is_not_text_gives_none`.
  - Docker: `test_bash_streams_output_while_it_runs` in `test_shell.py`: `run_bash(sandbox, "echo a; sleep 1; echo b", on_output=got.append)` gives at least two pieces, and joined they equal the result's `output`; `test_python_streams_output_while_it_runs` the same through `Interpreter.run`.
  - Existing tests still pass (no `on_output`: behaviour unchanged).
- [ ] **Step 2: Run:** fail. **Step 3: Implement.** **Step 4: Run** unit and Docker sandbox tests. **Step 5: Commit** `feat(sih): the host passes streamed output to a callback`.

---

### Task 5: Tools and sessions pass the callback down

**Files:**
- Modify: `src/harness/tools/bash/tool.py`, `src/harness/tools/python/tool.py`, `src/harness/tools/registry.py`, `src/harness/agent/session.py` (`open_session`), `src/harness/agent/planning.py` (`open_look`)
- Test: `tests/tools/bash/test_tool.py`, `tests/tools/python/test_tool.py`, `tests/tools/test_registry.py`, `tests/agent/test_planning.py` (and the session tests that use `open_session`)

**Interfaces:**
- Produces: `make_bash(container, on_output: Callable[[str], None] | None = None)` and `make_python(interpreter, on_output=None)` call `run_bash(container, command, on_output=on_output)` and `interpreter.run(code, on_output)`; `build_tools(..., on_output=None)` and `build_look_tools(..., on_output=None)` pass it to both; `open_session(..., on_output=None)` and `open_look(..., on_output=None)` pass it to the tools they build.

- [ ] **Step 1: Failing tests:** `test_bash_hands_its_output_callback_to_run_bash` (monkeypatch `tool.run_bash` as the existing tests do; its fake now takes `on_output`; assert it received the callback), the same for python, `test_build_tools_passes_the_callback_to_bash_and_python`, `test_build_look_tools_...`, and `test_open_look_passes_the_callback` (follow how `test_planning.py` fakes the container).
- [ ] **Step 2:** run: fail. **Step 3:** implement; update the existing fakes in these test files to accept `on_output`. **Step 4:** run the offline suite. **Step 5:** commit `feat(sih): tools and sessions take an output callback`.

---

### Task 6: LiveView

**Files:**
- Create: `src/harness/chat/live/view.py`
- Test: `tests/chat/live/test_view.py`

**Interfaces:**
- Consumes: `BarWriter`, `BAR`; `harness.chat.render.say`; `harness.agent.session.Step`; `harness.metering.usage.format_duration`.
- Produces `class LiveView`: `__init__(self, console: Console, clock: Callable[[], float] = time.monotonic)`; `start()` (turn begins: counters reset, status line on); `stop()` (prints the unfinished line, status line off; safe to call twice and when never started); `delta(step)`; `output(text: str)` (the callback for commands); `step(step) -> bool` (call for every non-delta step before it is printed: updates the status, prints the unfinished line, returns `True` when the step must not be printed); `output_shown: bool`; `status_text() -> str` (the status line without the glyph, for tests).
- Behaviour: text deltas print finished lines through `console.print(Text(line))` (never `str`, so `[red]` is literal) and keep the unfinished line in the `Live` area; output text is printed the same way in `green`; a change of style flushes the unfinished line first. Status label: `thinking` at start and after a tool result and on thought deltas; `writing` on text and call deltas; `running <name>` from a `tool_call` step until the next `tool_result`. `step()` returns `True` only for a `text` step when text deltas were shown since the last final step. A `tool_call` step resets `output_shown` and the output cap; a `tool_result` leaves `output_shown` for the caller to read.

- [ ] **Step 1: Failing tests** with `Console(file=StringIO(), width=40, force_terminal=False)` and a fake clock:
  - `test_streamed_text_is_printed_behind_the_bar_and_the_rest_on_stop`: deltas `"Hello "`, `"world\nmore"` print `│ Hello world`; after `stop()` also `│ more`.
  - `test_the_status_says_what_is_happening`: after `start()` `status_text() == "thinking · 0 s"`; after a call step for `bash` it says `running bash`; after the matching result `thinking`; a text delta of 80 characters at clock +3 s gives `writing · 3 s · ~20 tokens` (thought deltas count too; the label stays `thinking` for them).
  - `test_the_final_text_is_not_printed_again_after_it_was_streamed`: deltas then `step(Step("text", "", {...}))` is `True`; and `test_a_final_text_with_no_deltas_is_printed` (`step(...)` is `False`) (Review Focus 4).
  - `test_the_unfinished_line_is_printed_before_a_box`: a text delta `"abc"` then `step(Step("tool_call", "bash", {}))`: `│ abc` is already in the output.
  - `test_model_text_cannot_look_like_a_harness_line_or_markup`: a delta `"[red]x[/red]\nsih: done\n"` prints `│ [red]x[/red]` and `│ sih: done`, and no printed line starts with `sih:` (Review Focus 3).
  - `test_command_output_is_shown_and_capped`: `output("a\n")` prints `│ a`, `output_shown` is `True`; then output of 25,000 characters in several calls prints at most `OUTPUT_CAP` characters and exactly one `sih:` line saying the rest is not shown; a later `tool_call` step resets both (Review Focus 1).
  - `test_stop_twice_and_without_start_is_harmless` and `test_the_unfinished_line_is_printed_when_stopped_after_an_error` (call `stop()` as a `finally` would).
- [ ] **Step 2:** run: fail. **Step 3: Implement.** `rich.Live(console=console, transient=True, refresh_per_second=8, get_renderable=...)` shows the unfinished line (`BarWriter.partial`) above the status line; width for `feed` is `console.width`. Constants `OUTPUT_CAP = 20_000`, `CHARS_PER_TOKEN = 4`, `GLYPHS = "|/-\\"` at the top of the module. **Step 4:** tests, ruff, pyrefly. **Step 5:** commit `feat(sih): LiveView shows status, streamed text and command output`.

---

### Task 7: The chat uses it

**Files:**
- Modify: `src/harness/chat/render.py` (`render_step`, `_result`), `src/harness/chat/turn.py` (`show_steps`), `src/harness/chat/commands/registry.py` (`ChatContext.view`), `src/harness/chat/terminal.py` (`run_chat(..., view: LiveView | None = None)`, `self.view`), `src/harness/cli.py`
- Test: `tests/chat/test_render.py`, `tests/chat/test_terminal.py`, `tests/chat/goal/test_screen.py`, `tests/test_cli.py`, `tests/chat/fakes.py` (add `view` where the fake contexts need it)

**Interfaces:**
- `render_step(console, step, streamed: bool = False)`: with `streamed`, a result's output box and its `(no output)` note are skipped; its error box and notes (exit code, timed out, restarted) stay.
- `show_steps(context, steps)`: calls `context.view.start()` first and `context.view.stop()` in a `finally`; a `delta` step goes only to `view.delta`; for other steps: trace, meter, then `if not view.step(step) and not memory_lines.show(step): render_step(context.console, step, streamed=view.output_shown)`.
- `cli.py`: `view = LiveView(console)`; `open_session(..., on_output=view.output)`; the `open_look` lambda also passes `on_output=view.output`; `run_chat(..., view=view)`. `run_chat` makes `LiveView(console)` itself when none is given.

- [ ] **Step 1: Failing tests:**
  - `test_render.py`: `test_a_streamed_result_shows_only_its_error_and_notes`: `render_step(console, Step("tool_result", "bash", {"output": "a\n", "exit_code": 1}), streamed=True)` prints `exit code 1` and not `a`; and an empty-output streamed result prints no `(no output)`; `streamed=False` is unchanged.
  - `test_terminal.py` / `chat/goal/test_screen.py`: `test_deltas_are_shown_but_not_traced`: a scripted session whose steps start with deltas: the trace has no `delta` entries; the final text is on screen once; `test_the_view_is_stopped_when_the_turn_fails` (steps raise): `stop` was called (Review Focus 2).
  - `test_cli.py`: the fake `run_chat` gets `view=None` in its signature; `test_the_session_and_the_look_get_the_views_output`: `calls.session["on_output"]` is the view's `output` and `run_chat` got that view.
- [ ] **Step 2:** run: fail. **Step 3:** implement. **Step 4:** full offline suite, ruff, pyrefly, `tests/test_dependencies.py`. **Step 5:** commit `feat(sih): the chat shows turns live`.

---

### Task 8: Docs, a real turn, the finish

**Files:**
- Modify: `self-improving-harness/README.md` (a "Live output" section: what the screen shows, the `│ ` bar, the estimate), `self-improving-harness/docs/components.md` (new row 27 "Live output while working", done; fix the totals), `self-improving-harness/docs/notes/v1.md` (live result)
- Copy after it all passes: the spec to `self-improving-harness/docs/specs/2026-12-12-sih-streaming-design.md` and this plan to `.../docs/plans/` (the originals stay in `agent-home/docs`)

- [ ] **Step 1: Docker suite:** `uv run pytest -q -m docker`: green.
- [ ] **Step 2: Real run** with the real model on a demo folder, input piped from a file (no animation without a terminal, so check the text): a turn that runs a command which prints over time (`for i in 1 2 3; do echo $i; sleep 1; done`). Expect: reply lines start with `│ `, the three numbers appear as output lines, the reply text appears once, `used:` line present, trace has no `delta` entries. Then a one-bug `/goal`: still done in about one round. Record the numbers in `docs/notes/v1.md`. The owner watches the animation by eye.
- [ ] **Step 3:** README, `components.md`, copy the docs. **Step 4:** full offline suite, ruff, pyrefly. **Step 5:** commit `docs(sih): live output`.
