Read and follow [AGENTS.md](AGENTS.md).

## Reporting style
When reporting to me:
- Extremely concise. Sacrifice grammar for concision.
- Always reply in bullet points.
- Clearly highlight any issues/errors and next action items.

## New repos
- Create any new repo as a new top-level folder in `agent-foundry` (monorepo of many repos, `../agent-foundry`). Never a standalone repo.
- All future work happens there.

## Docs location
- Every spec, design, plan and spike note goes in this repo's `docs/` (`docs/superpowers/specs/`, `docs/superpowers/plans/`). This repo is the control plane for everything built.
- Never put them only in `agent-foundry` or a worktree. Implementation happens in a separate folder or worktree.
- After implementation is done, copy the docs into the implementation folder too.
