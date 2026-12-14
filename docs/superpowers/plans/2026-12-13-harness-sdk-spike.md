# Spike: can OpenAI's SandboxAgent be your "any model" harness SDK?

## Context

- **Want:** a ready-made agent harness, used as a Python library, that runs any model.
- **Doubt:** many SDKs exist, so building another needs a proven reason.
- **Claude Agent SDK:** ruled out. Neither Anthropic nor OpenRouter supports non-Claude models in it.
- **OpenAI `SandboxAgent`:** next best candidate, but weaker than I first told you. Read in its source (v0.27.0), not yet run:
  - Default capabilities are `Filesystem`, `Shell`, `Compaction`.
  - `Filesystem` edits files with `apply_patch`, a custom grammar tool. On the Chat Completions route the SDK raises an error for it, whatever the model.
  - `Compaction` (shrinking long chats) needs the Responses API. OpenRouter supports it only for OpenAI models served by OpenAI or Azure.
  - So the default agent should fail on DeepSeek or Qwen over Chat Completions. A trimmed one may work.
- **Outcome:** a go/no-go backed by data: adopt it trimmed, or build a thin harness of your own.
- **Throwaway code:** no test suite, no reuse. Not connected to sih.

## What gets tested

| Config | Capabilities | Route | Models | Purpose |
|---|---|---|---|---|
| A1 | defaults | Chat Completions | DeepSeek, Qwen | Confirm the failure and record the error. One task, once |
| A2 | defaults | OpenRouter `/responses` | DeepSeek, Qwen | Does `apply_patch` survive there? One task, once |
| B | `Shell` only | Chat Completions | DeepSeek, Qwen | Can models edit files through shell alone? |
| C | `Shell` + `Filesystem` with a plain edit tool | Chat Completions | DeepSeek, Qwen | **The candidate** |
| D | defaults | OpenRouter `/responses` | one small OpenAI model | Control: shows the tasks and setup are sound |

- **Models:** `deepseek/deepseek-v4.1-flash-1017`, `qwen/qwen3.8-flash`, control `openai/gpt-5.4-mini` (check the ID on OpenRouter first; else the nearest small OpenAI model).
- **Tasks:** 4 small Python bug fixes, each needing file edits; at least one spans two files.
- **Runs:** B, C and D do every task twice: 16 + 16 + 8 = 40, plus 4 probes for A = 44 runs.
- **If A2 works:** note it as a second viable route. Don't expand the spike.

## Files

```
agent-foundry/harness-sdk-spike/
├── README.md            # "throwaway", how to run
├── pyproject.toml       # openai-agents[docker]==0.27.0, python-dotenv
├── .env.example         # OPENROUTER_API_KEY=
├── .gitignore           # .env, results/
├── image/Dockerfile     # python:3.13-slim + git + pytest
├── tasks/<name>/        # prompt.md, repo/ (buggy code), check/ (tests used for grading)
└── src/harness_spike/
    ├── __init__.py
    ├── main.py          # entry point: run the matrix, print the table
    ├── configs.py       # A1, A2, B, C, D as data
    ├── edit_tool.py     # replace_text + write_file in one function tool
    └── runner.py        # one run: sandbox, agent, grading, result row
```

- Flat package: 3 modules plus the entry point.
- Imports go one way: `main` → `runner` → `configs` → `edit_tool`.

## Steps

1. **Set up**
   - New worktree and branch `spike/harness-sdk` in `agent-foundry`; build the image.
   - **You:** put `OPENROUTER_API_KEY` in the spike's `.env`. I won't read or print it.
2. **Connect one model**
   - Chat route: `OpenAIChatCompletionsModel` with `AsyncOpenAI(base_url="https://openrouter.ai/api/v1")`.
   - Responses route: `OpenAIResponsesModel` with the same client.
   - `set_tracing_disabled(True)`, as there is no OpenAI key.
   - `DockerSandboxClient`: the docs say to use Docker or a hosted sandbox on Windows.
3. **Run probes A1 and A2.** Save the exact errors.
4. **Build the edit tool for C**
   - Use the SDK's own hook, `Filesystem(configure_tools=...)`, to swap `apply_patch` for a plain function tool. No SDK patching.
   - If the hook won't take a function tool, pass it through `SandboxAgent(tools=[...])` and record that.
5. **Smoke test** one task on C and D, then run B, C and D in full.
6. **Grade every run**
   - After the agent stops, copy the untouched `check/` tests into the sandbox and run them there. The agent's own claim doesn't count.
   - Record pass/fail, turns, tool errors, tokens, dollars, seconds.
   - Label each failure `harness` (tool rejected, bad format, crash) or `model` (wrong fix).
7. **Write findings** and give the verdict.

## Limits

- Per run: 25 turns, 5 minutes.
- Whole spike: stop at **$2**, computed from token usage and OpenRouter prices.

## Decision rule (fixed before running)

| Result | Verdict |
|---|---|
| D passes under 7 of 8 | Setup or tasks are broken. Fix them; no verdict yet |
| C passes 13+ of 16, and 6+ of 8 for each model | **Adopt** `SandboxAgent`, trimmed. Don't build your own |
| C falls short, mostly `harness` failures | **Build** a thin harness. The failures are its requirements list |
| C falls short, mostly `model` failures | A new harness won't fix it. Try a stronger model before deciding |

- If B does as well as C, drop the edit tool: simpler.
- **Not covered:** long chats. Without `Compaction`, non-OpenAI models have no built-in context trimming. Even an "adopt" verdict leaves that piece for us to build.
- 4 tasks run twice is a small sample: enough to choose a direction, not to rank models.

## Docs

- Plan: copy this file to `agent-home/docs/superpowers/plans/2026-12-13-harness-sdk-spike.md` first.
- Findings: `agent-home/docs/superpowers/specs/2026-12-13-harness-sdk-spike-findings.md`.
- Copy both into the spike folder when done.
- Nothing is pushed without asking you.

## Verification

- `docker build -t harness-spike image` succeeds, and `git` and `pytest` run inside it.
- Before any model call, the `check/` tests **fail** on each task's buggy code and **pass** on a known fix.
- `uv run python -m harness_spike.main --config C --task <name>` completes one real run and writes a result row.
- The full matrix prints a table covering all 44 runs, with crashes counted as failures and total spend under $2.
- No spike containers remain afterwards (`docker ps -a`).
