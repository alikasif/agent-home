# Anchored Reference: design

Status: DRAFT, awaiting approval. Nothing is built yet.
Source idea: Böckeler, "Anchoring AI to a reference application" (Thoughtworks, 25 Sep 2025).

## Intent and why
Our standards (`docs/coding-standards.md`, 157 lines of prose) are not enforced by anything. The article's idea is to keep a compilable reference app as the source of truth, give an AI assistant access to it, and use it to generate conforming code and to detect drift. We want to build that as a polished, usable tool, then write a Towards Data Science article saying "this works, here is how to build it".

## Goals
- A reference app that follows every standard and passes its own checks.
- An MCP server exposing (a) pattern samples from the reference and (b) the reference's git commits and diffs.
- A CLI: `anchor check <repo> --since <ref-commit>` writes a drift report; the human edits it; `anchor fix <report>` closes the gaps.
- Deterministic tools (ruff, pyrefly) run first. The AI covers only what they can't check.
- A small evaluation for the article: drift detection with the anchor vs. a baseline prompt that only has the prose standards.

## Non-goals
- Not a general linter or a codemod engine (the article itself says use OpenRewrite-style tools for mechanical changes).
- No multi-language support. Python only.
- No auto-merge. A human always reviews the report before fixes are written.

## Anti-goals (failure even if it "works")
- A demo where the reference commit is so trivial that a regex does the job. At least one demo commit must need judgment.
- Claiming results the evaluation doesn't support. The article reports what we measured, including where the baseline does as well.

## Constraints
- Python 3.13, uv only, pyrefly, ruff, pytest with anyio (per our standards).
- The reference app is async, so the anyio standard is exercised.

## Approaches considered
- **A (recommended): reference app + MCP server + CLI.** Faithful to the article, producing a tool others can copy. Costs the most to build.
- **Prompt-only:** put the reference code in a skill or markdown file. Cheap, but it is the "exam code in pencil" the article argues against, and it makes a weak article.
- **Codemods only:** deterministic and reliable, but it skips the AI question the article is about.
Recommended: A. Only A was spelled out in the earlier conversation, so the others here are my reconstruction and the choice is open.

## Design
- New repo `D:\GitHub\anchored-reference` with `reference-app/` (a small async service), `anchor/` (MCP server and CLI), `evals/`.
- Pipeline for `check`: ruff and pyrefly findings, then reference commit diff via MCP, then LLM drift report scoped to that diff, then human edit, then `fix`.
- Demo target: `agent_sdk` (chosen after a read-only scan, see "Target selection"). Three reference commits: add logging, switch async tests from asyncio to anyio, add early returns. The first is mechanical (control case), the other two need judgment.
- Second target (optional, for the data-science angle): `eda-agent`.

## Target selection (scan of sibling repos, grep heuristics, 2026-11-22)
| repo | py files | LOC | notes |
|---|---|---|---|
| agent_sdk | 76 | 5.7k | 18 test files; 15 files import asyncio, 0 anyio; logging in 21 of 58 src files (partial drift); 54 deeply nested `if`s |
| eda-agent | 8 | 2.5k | no tests, no logging, 31 `print(` calls; only 2 asyncio uses, both `asyncio.to_thread` |
| agent-foundry | 444 | 129k | already uses anyio (59 files); too large to hand-label |
| agents / leann | 261 / 283 | 22k / 70k | too large to hand-label |
| bookmarks-organizer, agent-fuse, progressive-context-disclosure | small | 0.4-2.9k | few gaps of any of the three kinds |

Why `agent_sdk`: all three drifts exist in realistic amounts, mixed with already-compliant code (good for precision), and at 5.7k LOC the ground truth can be hand-labelled.
Caveats found:
- The anyio standard in `docs/coding-standards.md` covers async *testing* only. In `agent_sdk`, 8 test files import asyncio and the test config uses `pytest-asyncio` with `asyncio_mode = "auto"`. The 7 asyncio imports in src are outside the standard's scope, so the anyio commit must be scoped to tests or the report will flag false positives.
- `agent_sdk` has only 2 commits. That doesn't matter, since the reference commits come from the reference app, not the target.
- The counts are grep heuristics. Hand-labelling will refine them.
Why `eda-agent` is only the optional second target: it has no tests and almost no async, so it exercises only the logging (31 `print(` calls) and early-return drifts. It is a good fit for the article's data-science readers.
- Evaluation: for each commit, compare the drift report with and without the anchor against a hand-labelled list of true gaps. Report precision and recall.

## My calls (change any of these)
- Repo name and location; the three demo commits; precision/recall as the metric; Python only. (`agent_sdk` as the first target is now backed by the scan above.)

## Left to the builder
- MCP server framework and the model used for the report; report file format; how samples are chosen from the reference; how to label the ground truth.

## Open question
- Which model or provider should the tool call for the report and fix steps, and is there an API budget for the evaluation runs?
