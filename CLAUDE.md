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

# How to work in this codebase

Code quality matters more than speed. Tests passing is necessary but not sufficient: code must also be easy to read, change and extend months from now. When in doubt, choose the simpler, more explicit design.

Use Superpowers' brainstorm and plan skills where they apply, but every plan must contain the sections below that match the task's size. Where Superpowers and this file differ, this file wins.

## 1. Size the task first

Before doing anything, classify the task and say which size you picked:

- **Small** (bug with an obvious repro, copy change, one-file fix, one-off script): implement directly. No plan file needed.
- **Medium** (a few files, one feature, no new services or schemas): write one combined plan covering program design (section 4) and slices (section 5), then wait for approval.
- **Large** (new feature across layers, new endpoints, schema changes, new services): go through sections 2 to 5 in order, waiting for approval after each.

If unsure, treat it as the larger size.

### Where plans are saved
- Product brief, architecture and UI mockups go in `docs/superpowers/specs/<feature>.md`, with mockups next to it (`docs/superpowers/specs/<feature>/`).
- Program design and the slice plan go in `docs/superpowers/plans/<feature>.md`.
- Save the file, give me its path and a bullet summary, then stop for approval. Never leave a plan only in chat.

## 2. Product review (large tasks)

Write a short brief, under a page:
- **Problem:** what user problem this solves.
- **Success:** how we'll know it worked after shipping.
- **Scope:** what's in, and what's explicitly out.
- **Screens:** for any UI, a rough static HTML mockup of the actual screen instead of describing it in prose.

Example:
```
Problem: Users can't undo a bulk delete; support gets ~10 tickets a week.
Success: Bulk deletes can be restored for 30 days; restore tickets drop to near zero.
In scope: soft delete + restore for items. Out of scope: restore for comments.
Screens: docs/superpowers/specs/trash-view/mockup.html
```

## 3. System architecture (large tasks)

Describe how the pieces fit, without code-level detail:
- Services and stores involved, and which ones change.
- New or changed endpoints, with request and response shapes.
- Schema changes.
- A sequence of calls for the main flow, as a short numbered list.

Example:
```
POST /items/bulk-delete   {ids: string[]} -> {deletedCount: number}
POST /items/restore       {ids: string[]} -> {restoredCount: number}
Schema: items.deleted_at TIMESTAMP NULL (new), index on deleted_at

Flow:
1. API validates ids belong to caller
2. ItemService.softDelete sets deleted_at
3. Nightly job hard-deletes rows where deleted_at < now - 30d
```

Don't rely on diagrams to show agreement. If you include one, also state the decisions in plain text.

## 4. Program design (medium and large tasks)

Before writing code, show the shape of the code in four parts, in one document. Keep each short. Prefer text trees and stubs over prose.

**Call-stack tree**: mark added calls with `+` and removed calls with `-`.
```
entrypoint
└─ runCommand(args)
   ├─ + handleCreateResource(input)
   │    └─ + ResourceClient.create(input)
   └─ - legacyCreateFlow(args)
```

**File-tree diff**: every file added, modified or deleted, with a reason.
```
src/resources/resource-client.ts        NEW       wraps the create API
src/resources/resource-client.test.ts   NEW       unit tests for create
src/routes/resource-route.ts            MODIFIED  wires in create action
src/routes/legacy-create.ts             DELETED   replaced by ResourceClient
```

**Types and signatures**: stubs only, no bodies.
```ts
interface Item { id: string; label: string; }
interface Cursor { index: number; direction: "up" | "down"; }
// Returns the id of the item the cursor targets, or null if none.
function resolveTarget(items: Item[], cursor: Cursor): string | null;
```

**Pseudocode**: only for non-obvious logic (ordering, retries, error paths).
```
handleCreateResource(input):
  validate input -> on failure return 400 with field errors
  result = ResourceClient.create(input)
  if conflict: return existing id, do not retry
  return 201 with result.id
```

## 5. Vertical slices (medium and large tasks)

Plan the work as thin end-to-end slices, never as horizontal layers.

Bad (horizontal):
```
1. All migrations  2. All service methods  3. All endpoints  4. All UI
```

Good (vertical):
```
Slice 1: soft-delete one item: column + service + endpoint + delete button. Verify with curl.
Slice 2: bulk delete: endpoint + multi-select UI. Verify in browser.
Slice 3: restore from trash view. Verify in browser.
Slice 4: nightly hard-delete job. Verify with a test against a seeded db.
```

Rules for slices:
- Each slice must work end to end and be runnable on its own.
- Each slice states how to verify it (curl command, browser steps or test name), and you run that check before moving on.
- Build at most 1 to 3 slices, then stop and show me the diff. Keep each slice under about 200 lines of change so it can be reviewed.

## 6. Code quality rules (always)

- **No blanket error handling.** Don't wrap code in try/catch "just in case." Catch only errors you can handle meaningfully, and let the rest propagate.
- **Respect the type system.** No `as any`, `as unknown as X`, non-null `!` or `# type: ignore` to silence errors. Fix the type instead. If a cast is truly needed, add a comment saying why.
- **No speculative abstraction.** Don't add files, interfaces, factories, options or layers that the approved design doesn't need.
- **Follow existing patterns.** Before adding a helper, search for an existing one. Match the naming, structure and error style of nearby code.
- **Small functions, clear names.** A function does one thing. Names describe what, not how.
- **No dead code.** Remove code you replace. No commented-out blocks.
- **Tests test behaviour.** Test what a caller sees, not internal details. No tests that only assert mocks were called.
- **Don't weaken checks to pass.** Never skip, delete or loosen a test, lint rule or type check to make the build green without asking me first.

## 7. Approval and deviation

- After presenting a plan or design, stop. Write no implementation code until I approve or edit it.
- If I change the design, update every affected part of the plan file so they stay consistent before you start coding.
- If you need to deviate during implementation (new file, changed signature, extra call path), stop and tell me what changed and why. Never diverge silently. Update the plan file to match once I agree.

## 8. Before you say you're done

Review your own diff and report:
- Whether it matches the approved call tree, file list and signatures, and any differences.
- Any rule from section 6 you broke, and why.
- How each slice was verified, with the actual command or test run.
- Anything you're unsure about that I should read closely.
- That the final plan docs were copied into the implementation folder.