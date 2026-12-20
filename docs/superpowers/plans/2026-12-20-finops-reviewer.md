# FinOps review skill: plan

**Goal:** a `finops-review` skill, run in its own subagent, pressure-tests every plan's lines of code, tokens and dollar cost. No plan goes to Kasif for approval, and no build starts, without its `APPROVED` verdict.

**Size:** medium (one new skill, edits to two rule/workflow docs, no code).

## Design

**When it runs**
1. Main agent writes a medium/large plan (or a design that proposes a build).
2. Main agent runs `/finops-review` (forked subagent) with the plan path and any budget Kasif set.
3. Reviewer writes a `## FinOps review` section at the end of the plan file with its verdict.
4. `CHANGES_NEEDED` → main agent revises the plan, re-runs the reviewer. After 2 failed rounds, stop and show Kasif both views.
5. Only an `APPROVED` plan goes to Kasif. Kasif's approval is still needed after that.
6. Re-run the reviewer when a deviation changes scope (new file, new component, more runs or a different model).

Small tasks (no plan) are exempt.

**What it checks**
- **Lines of code:** does the estimate match the file-tree diff and slices? Is each component's number believable? Compare with similar past builds (`git diff --stat` of merged work in `agent-foundry`).
- **Tokens:** runs × passes × tokens per run, per model, for both build and test. Are the assumptions stated, and are retries, tool output and context growth counted?
- **Dollars:** prices checked against a current official source and cited with a date. Arithmetic re-done.
- **Budget:** total against the cap. Are there caps, stop points and a key limit? Is there an overrun or missing headroom?
- **Cheaper path:** a smaller model, fewer runs, caching or a cut slice, when one would save over 20% without hurting the goal.

**Output** (written into the plan file)
```
## FinOps review (2026-12-20, finops-review)
Verdict: APPROVED | CHANGES_NEEDED
Estimate (low / expected / high): lines 1.6k / 2.0k / 2.6k; tokens 9M / 12M / 18M; cost $7 / $10 / $15
Budget: $20 cap, high case within cap
Prices: DeepSeek V4 Pro $0.435/$0.87 per 1M (openrouter.ai/models, checked 2026-12-20)
Issues:
1. Test runs omit retries; add 20% headroom
Cheaper path: none found
```

**Long-term cost**
```
Likely next change: track actual spend against the estimate -> new section in the done report, no agent change
Quicker option rejected: a checklist line in coding-workflow.md only -> self-review, no independent pressure test
Refactor needed first: none
Debt accepted: skill lives only in agent-home; fine while every plan is written here
```

## Tech stack
```
Form:
  A. Agent only (.claude/agents): independent context; no /command, must be dispatched by hand
  B. Plain skill: /finops-review works; runs inside the planner's own context, so it reviews its own numbers
  C. Skill with `context: fork` (SKILL.md frontmatter, checked in code.claude.com/docs/en/skills): /finops-review
     works, and it runs in a fresh subagent that sees only the plan, with its own model and effort
  Recommend C: a slash command plus an independent reviewer, in one file
Scope (applies to every project built through agent-home):
  A. Skill in agent-home/.claude/skills: loads in every agent-home session. All plans are written in
     agent-home/docs, so every plan is reviewed here whatever repo it builds
  B. A plus a global install (~/.claude/skills, by script): also works in sessions started in other repos;
     a second copy to keep in sync
  C. Copy into each repo: drifts
  Recommend A: the docs rule already forces every plan through agent-home; add B later if needed
Model:
  A. opus, effort high: strongest reasoning on numbers; costs most per run
  B. sonnet: cheaper; weaker at catching arithmetic and assumption gaps
  C. haiku: cheapest; not reliable for pressure-testing
  Recommend A: one run per plan, so the cost is small and errors here cost more (also your standing rule: top tier = opus high)
Tools: Read, Grep, Glob, Bash (git diff --stat only), WebSearch, WebFetch, Edit (only its own section of the plan file)
```

## File-tree diff
```
.claude/skills/finops-review/SKILL.md  NEW    context: fork, model: opus, effort: high (~90 lines, short description to keep context cost low)
.claude/rules/coding.md             MODIFIED  new gate: "FinOps: ..."
docs/coding-workflow.md             MODIFIED  "Size and cost" section: FinOps review step and output format
AGENTS.md                           MODIFIED  list finops-review under .claude/skills
```
Then run `scripts/sync-standards.ps1` and commit the synced copies in `agent-foundry` (coding.md, coding-workflow.md).

## Slices
- **Slice 1:** skill file, gate and workflow text. Verify: run `/finops-review` on `docs/superpowers/plans/2026-12-19-agent-sdk-compare.md` (it has a $20 budget) and check that it writes a sensible verdict section. Run it on a scratch copy so the real plan is not changed.
- **Slice 2:** AGENTS.md line + sync to agent-foundry. Verify: `git diff` in agent-foundry shows only the two synced files.

## Size and cost
```
Lines: ~115 (skill ~90, coding.md +2, coding-workflow.md +20, AGENTS.md +1); no code or tests
Cost: build $0 (subscription); test 1 opus reviewer run on a scratch plan, $0 (subscription)
Budget: none set
```

FinOps review: not run. This plan creates the skill, so Kasif approves it directly.
