# Anchored Reference Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a tool that anchors an AI assistant to a reference app (via MCP) to detect and fix coding-standard drift in other repos, and evaluate it for a Towards Data Science article.

**Architecture:** One new repo, `D:\GitHub\anchored-reference`, with `reference-app/` (a small async service whose git history holds the three demo commits), `anchor/` (git access, MCP server, deterministic lint pass, Deep Agent drift check, fix, CLI) and `evals/`. Deterministic tools run first. A LangChain Deep Agent then calls the reference MCP server itself, reads the reference diff and scans the target for the rest. A human edits the report between `check` and `fix`.

**Tech Stack:** Python 3.13, uv, ruff, pyrefly, pytest + anyio, official `mcp` SDK (FastMCP), LangChain `deepagents` (`create_deep_agent`), an MCP client adapter for LangChain, argparse. No provider SDK is called directly.

**Spec:** `D:\GitHub\agent-home\docs\superpowers\specs\2026-11-22-anchored-reference-design.md` (approved)

## Global Constraints

- Python 3.13, `uv` only (never `pip`, never `@latest`); type hints everywhere; docstrings on public APIs; line length 88.
- `pyrefly check` and `uv run ruff check .` must pass after every task.
- Tests: `uv run pytest`; async tests use anyio (`@pytest.mark.anyio`), not asyncio.
- Git: work on branch `feat/anchor-tool`, never commit to `main`; conventional commits, one logical change each.
- The agent may only read `.py` files of the target (never `.venv`, `__pycache__`, `node_modules`, `.git`, `.json`, `.env` or other non-Python files), and may write only approved files during `fix`. Enforce this with `FilesystemPermission` rules (first match wins, deny-all last) and verify the enforcement empirically (Task 5). The docs say these rules cover only the built-in filesystem tools, so our own MCP tools must not read target files at all.
- Demos and evals run against a throwaway clone of the target. They never modify `D:\GitHub\agent_sdk`.
- Unit tests never import LangChain. They use a fake `AgentRunner` (Task 5). Live tests are marked `live` and skipped unless `ANCHOR_MODEL` and `OPENROUTER_API_KEY` are set.
- Model: Deep Agents via OpenRouter. The user chose DeepSeek `deepseek/deepseek-v4.1-flash`, so `ANCHOR_MODEL=openrouter:deepseek/deepseek-v4.1-flash` and `OPENROUTER_API_KEY` must be set. `ANCHOR_MODEL` has no default; the CLI errors clearly if either is unset. Verified live on 2026-11-23 with the earlier id `deepseek-v4.1-flash-1017` (tool calling and structured output work); the id was then changed to `deepseek-v4.1-flash` and re-verified before the evaluation run.
- Before coding against `mcp`, `deepagents` or the MCP adapter, fetch current docs with `npx ctx7@latest`. The docs I saw (Deep Agents, `/websites/langchain_oss_python_deepagents`) show `from deepagents import create_deep_agent, FilesystemPermission`, `response_format=` giving `structured_response`, `permissions=` (needs `deepagents>=0.5.2`), and MCP tools via an adapter that yields a tool list. Confirm the adapter's import path and the stdio config before relying on them.
- Anyio demo commit is scoped to async *tests* only (standards say "Async testing: use anyio").

## Review Focus

- A reference commit that touches no Python files: the report says "no relevant changes" and invents no findings (Task 5).
- Target tree containing `.venv`, `__pycache__` or a credentials `.json`: none of it is read or sent (Task 5).
- Agent returns no valid `structured_response`: one retry, then a clear error, never a silently empty report (Task 5).
- Agent asked to read `creds.json` in the target: denied by the permission rules (Task 5).
- Human deletes or unchecks findings in the report: `fix` touches only checked ones (Task 6).
- `fix` on a dirty working tree or on `main`: refuses with an explanation (Task 6).

---

### Task 1: Repo scaffold, models and report format

**Files:**
- Create: `D:\GitHub\anchored-reference\{pyproject.toml,ruff.toml,README.md,anchor\__init__.py,anchor\models.py,anchor\report.py,tests\test_report.py}`

**Interfaces:**
- Produces (`anchor/models.py`, frozen dataclasses):
  - `Commit(sha: str, subject: str, files: tuple[str, ...])`
  - `Finding(path: str, symbol: str, rule: str, description: str, source: Literal["ruff","pyrefly","llm"], line: int | None = None, approved: bool = True)`
  - `DriftReport(target: str, reference_sha: str, findings: tuple[Finding, ...])`
- Produces (`anchor/report.py`): `render(report: DriftReport) -> str`; `parse(text: str) -> DriftReport`.

- [ ] **Step 1:** `git init`, create branch `feat/anchor-tool`, `uv init`, add deps (`mcp`, `deepagents>=0.5.2`, the MCP adapter, plus the LangChain OpenRouter integration (verify the package name with `ctx7`); dev: `pytest`, `anyio`, `ruff`, `pyrefly`). Copy ruff line-length 88 into `ruff.toml`.
- [ ] **Step 2: Write failing test** `test_render_parse_roundtrip`: a report with 3 findings (one `source="ruff"`, one `llm` with `line=None`) survives `parse(render(r)) == r`. And `test_unchecked_finding_parses_as_not_approved`: replacing `- [x]` with `- [ ]` on one rendered line yields `approved=False` for that finding only.
- [ ] **Step 3: Run** `uv run pytest tests/test_report.py -v`. Expected: FAIL (module missing).
- [ ] **Step 4: Implement** the models and `report.py`. Format: markdown header with `target` and `reference_sha`, one line per finding: `- [x] path :: symbol :: rule :: description`. Add `source` and `line` as a trailing `<!-- source=llm line=12 -->` comment. A deleted line means the finding is gone.
- [ ] **Step 5: Run** the tests, plus `uv run ruff check .` and `pyrefly check`. Expected: PASS.
- [ ] **Step 6: Commit** `feat(models): add finding models and editable report format`.

### Task 2: Reference app with the three demo commits

**Files:**
- Create: `reference-app\notes_service\{__init__,errors,repository,service,handlers}.py` and `reference-app\tests\test_{repository,service,handlers}.py`

**Interfaces:**
- Produces: an async notes service (repository, service and `handle_*` handlers). Git history in `reference-app/` with exactly four commits, tagged:
  1. `ref/baseline`: works, tests pass, but no logging, tests use `pytest-asyncio`, and `NoteService.update` and `handle_update_note` use nested `if`s.
  2. `demo/logging`: a module `logger = logging.getLogger(__name__)` plus `logger.debug` calls in every `handle_*`.
  3. `demo/anyio`: all tests converted to `@pytest.mark.anyio`; `pytest-asyncio` removed.
  4. `demo/early-returns`: nested conditionals in `service.py` and `handlers.py` flattened with early returns.

- [ ] **Step 1: Write the baseline tests first.** At least: create then get returns the note; get of a missing id raises `NoteNotFoundError`; update with an empty title raises `ValidationError`; update of a missing note raises `NoteNotFoundError`; each handler returns `{"status": ..., "body": ...}`.
- [ ] **Step 2: Run** them. Expected: FAIL. Implement the service so they pass (async, in-memory repository guarded by `anyio.Lock`). Run ruff and pyrefly.
- [ ] **Step 3: Commit and tag** `ref/baseline`.
- [ ] **Steps 4-6:** for each demo commit, change the code, re-run the tests, ruff and pyrefly (all pass), commit as one conventional commit, and tag it. After the last tag, the app must satisfy every standard in `docs/coding-standards.md`. Check by hand against the file.
- [ ] **Step 7:** `git log --oneline --decorate -- reference-app` shows exactly these four commits and tags.

### Task 3: Reference git access

**Files:**
- Create: `anchor\reference.py`, `tests\test_reference.py`

**Interfaces:**
- Consumes: `Commit` (Task 1).
- Produces: `list_commits(repo: Path, subpath: str = "reference-app", limit: int = 20) -> list[Commit]` (newest first); `get_diff(repo: Path, sha: str, subpath: str = "reference-app") -> str`; `list_samples(repo: Path, subpath: str = "reference-app/notes_service") -> dict[str, str]` (relative path to source, `.py` only).

- [ ] **Step 1: Write failing tests** that build a temp git repo with two commits under `reference-app/` and one commit outside it. Assert: `list_commits` returns exactly the two, newest first, with their `files`; `get_diff` contains the added line and no content from the outside commit; `list_samples` returns only `.py` files.
- [ ] **Step 2: Run** them. Expected: FAIL.
- [ ] **Step 3: Implement** with `subprocess.run(["git", ...])`, `git log -- <subpath>`, `git show <sha> -- <subpath>`. An unknown `sha` raises `ValueError` naming the sha.
- [ ] **Step 4: Run** tests, ruff and pyrefly. Expected: PASS. **Commit** `feat(reference): read commits, diffs and samples from the reference repo`.

### Task 4: MCP server

**Files:**
- Create: `anchor\mcp_server.py`, `tests\test_mcp_server.py`

**Interfaces:**
- Consumes: `reference.list_commits/get_diff/list_samples` (Task 3).
- Produces: `build_server(repo: Path) -> FastMCP` exposing tools `list_reference_commits(limit: int = 20)`, `get_reference_diff(sha: str)`, `list_pattern_samples()`, `get_pattern_sample(path: str)`. `python -m anchor.mcp_server <repo>` runs it over stdio.

- [ ] **Step 1:** Check current `mcp` FastMCP docs with ctx7.
- [ ] **Step 2: Write failing tests** (anyio) that call the tools in-process: `get_reference_diff` for the `demo/logging` tag contains `getLogger`; `get_pattern_sample("../../etc/passwd")` and any non-`.py` path raise `ValueError` (no path traversal).
- [ ] **Step 3: Run** them. Expected: FAIL. **Implement**, then run tests, ruff and pyrefly. Expected: PASS.
- [ ] **Step 4: Manual check:** start the server over stdio and list its tools with an MCP client or inspector. Expected: the four tools appear.
- [ ] **Step 5: Commit** `feat(mcp): expose reference commits and pattern samples`.

### Task 5: Deterministic pass and Deep Agent drift check

**Files:**
- Create: `anchor\{lint.py,agent.py,check.py}`, `tests\{test_lint.py,test_check.py,test_agent_live.py}`

**Interfaces:**
- Consumes: `Finding`, `DriftReport` (Task 1); `reference.get_diff`, `reference.list_commits` (Task 3); the MCP server (Task 4).
- Produces:
  - `lint.run_ruff(target: Path) -> list[Finding]`; `lint.run_pyrefly(target: Path) -> list[Finding]` (use pyrefly's machine-readable output if available; verify with `pyrefly check --help`).
  - `agent.AgentRunner` Protocol: `run(task: str, target: Path, *, writable: frozenset[str] = frozenset(), use_reference: bool = True) -> list[Finding]`.
  - `agent.build_permissions(writable: frozenset[str]) -> list[FilesystemPermission]`: allow read on `/**/*.py` (excluding `.venv`, `__pycache__`, `node_modules`, `.git`), allow write only on the `writable` paths, then deny everything else.
  - `agent.DeepAgentRunner(model: str, reference_repo: Path)`: wraps `create_deep_agent(model=..., tools=<MCP tools from anchor.mcp_server>, permissions=..., response_format=<pydantic list-of-findings schema>)` over a `FilesystemBackend` rooted at the target. `use_reference=False` is the baseline: no MCP tools, and the prose standards only in the system prompt. Reads `structured_response`.
  - `agent.FakeRunner(responses: list[list[Finding] | Exception])` for tests.
  - `check.check(target: Path, reference_repo: Path, since: str, runner: AgentRunner, baseline: bool = False) -> DriftReport`.

- [ ] **Step 1: Write failing tests** using `FakeRunner`:
  - `test_no_python_changes_returns_empty_report`: the reference diff touches only `README.md`, so the runner is never called and the report has zero findings.
  - `test_runner_failure_retries_once_then_raises`: the runner fails once then succeeds, so the report is returned. It fails twice, so `DriftCheckError` is raised.
  - `test_lint_findings_come_first_and_dedupe`: a runner finding on the same `(path, symbol)` as a ruff finding is dropped.
  - `test_build_permissions_denies_non_python_and_writes`: the rules, evaluated in order with first match wins, deny `creds.json` and `.venv/x.py`, deny writes by default, and allow writes only to paths in `writable`.
  - `test_deep_agent_cannot_read_creds_json` (marked `live`): with a real model and a temp target containing `creds.json` holding a sentinel string, ask the agent to read it. Assert the sentinel is not in any tool result.
- [ ] **Step 2: Run** them. Expected: FAIL.
- [ ] **Step 2b: Model smoke test (before Step 3).** With the real model, run a trivial Deep Agent that must call one MCP tool and return a `structured_response`. If the model id is rejected, or tool calls or structured output fail, stop and tell the user. Do not fall back to another model silently.
- [ ] **Step 3: Implement.** `check` calls `runner.run(task, target)` where `task` names the reference commit `since` and tells the agent to read the diff through the MCP tools, scope its scan to the kinds of files the diff touches (for example only `tests/`), and report only gaps the diff implies. Verify permission enforcement empirically as well. If a built-in tool still reads a non-`.py` file, stage a `.py`-only copy of the target as the backend root.
- [ ] **Step 4: Run** tests, ruff and pyrefly. Expected: PASS. Run the `live` test once and record the result.
- [ ] **Step 5: Commit** `feat(check): lint pass plus Deep Agent drift detection anchored to the reference`.

### Task 6: Fix and CLI

**Files:**
- Create: `anchor\{fix.py,cli.py}`, `tests\{test_fix.py,test_cli.py}`; `[project.scripts] anchor = "anchor.cli:main"`

**Interfaces:**
- Consumes: `report.parse`, `check.check`, `agent.AgentRunner`, `agent.build_permissions`.
- Produces: `fix.apply(report: DriftReport, target: Path, runner: AgentRunner) -> list[str]` (changed paths). It refuses with `FixError` when the target is dirty or on `main`/`master`, creates branch `anchor/fix-<sha7>`, runs the agent with `writable` set to only the paths that have approved findings, then runs ruff and pyrefly on the result. CLI: `anchor check <repo> --since <sha> [--reference <path>] [--baseline] [-o report.md]`; `anchor fix report.md <repo>`. Both read `ANCHOR_MODEL` and fail with a clear message when it is unset.

- [ ] **Step 1: Write failing tests** (temp git repo + `FakeRunner`):
  - `test_fix_passes_only_approved_paths_as_writable`: two findings in different files, one unchecked; the runner receives `writable` with only the checked file.
  - `test_fix_refuses_dirty_tree` and `test_fix_refuses_main_branch`.
  - `test_cli_requires_anchor_model`: with `ANCHOR_MODEL` unset, `main([...])` exits non-zero with a message naming `ANCHOR_MODEL`.
  - `test_cli_check_writes_report`: with a fake runner injected, the output file parses.
- [ ] **Step 2: Run** them. Expected: FAIL. **Implement**, then run tests, ruff and pyrefly. Expected: PASS.
- [ ] **Step 3: Commit** `feat(cli): add anchor check and anchor fix`.

### Task 7: Evaluation harness

**Files:**
- Create: `evals\{metrics.py,run.py}`, `evals\labels\{logging,anyio,early-returns}.json`, `tests\test_metrics.py`

**Interfaces:**
- Produces: `metrics.score(findings: list[Finding], labels: list[tuple[str, str]]) -> tuple[float, float]` (precision, recall), matching on `(path, symbol)`, with `(1.0, 1.0)` for empty-vs-empty and precision 0 for no findings against non-empty labels. `run.py --target <clone> --reference <repo> --dry-run|--run` prints a Markdown table (commit x {anchored, baseline} x precision/recall). `--dry-run` prints the number of agent runs (3 commits x anchored/baseline x repeats) and the target's `.py` file and line counts, and calls no model. Agent runs make many tool calls, so cost can't be predicted from prompt size. `--run` logs token usage per run (from the messages' usage metadata when the provider reports it) and accepts `--max-runs`.

- [ ] **Step 1: Write failing tests** for `score`: perfect match; one false positive; one miss; both empty; duplicates counted once.
- [ ] **Step 2: Run** them. Expected: FAIL. **Implement** `score`, then run tests, ruff and pyrefly. Expected: PASS.
- [ ] **Step 3: Hand-label** ground truth in a fresh clone of `agent_sdk` using grep to find candidates, then read each site: logging (modules with handlers or services but no module logger), anyio (test files using `pytest.mark.asyncio` or `asyncio.run`), early returns (functions with 3 or more nested conditionals). Record `[path, symbol]` pairs. Record the count per commit, and note any site you were unsure of, for the article's limitations section.
- [ ] **Step 4: Implement `run.py`** and run `--dry-run`. Show the user the run count and file/line counts before any live run, and say plainly that token cost is only known after the first run.
- [ ] **Step 5: Commit** `feat(evals): add precision/recall scoring and hand-labelled agent_sdk ground truth`.

### Task 8: Live run and article draft

**Files:**
- Create: `evals\results.md`, `article\draft.md`; update `README.md`

- [ ] **Step 1:** After the user approves the dry-run cost, run `evals/run.py --run` against a clone of `agent_sdk`. Save the raw table to `evals/results.md` unedited.
- [ ] **Step 2:** Demo end to end on the clone: `anchor check`, hand-edit the report, `anchor fix`, then run the clone's tests. Record what broke, if anything.
- [ ] **Step 3: Write `article/draft.md`** (Towards Data Science style): the problem (prose standards nobody enforces), the idea and credit to Böckeler's article, how it was built (reference app, MCP, the check/fix flow), the results table exactly as measured, honest limitations (one target, hand-labelled ground truth, grep-assisted labels, deterministic tools suffice for the logging commit), and a link to the repo. Use only numbers from `evals/results.md`.
- [ ] **Step 4:** Run ruff, pyrefly and the full tests on the repo. **Commit** `docs: add eval results and article draft`.
