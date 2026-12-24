# black-factory: program design, stringent verification

- **Size:** Large
- **Status:** approved by the owner 2026-12-20
- **Spec:** `docs/superpowers/specs/2026-12-20-black-factory-verification-design.md` (approved 2026-12-20)
- **Covers:** the four testers, the checklist, the code-quality gates, the endpoint rules, the watch window, the reviewer's model
- **Slices:** at the end of this file

## Choices made here
- **The code-quality stations run in a new job `quality` in `karen.yml`, not in `checks.yml`.** `checks.yml` runs the PR's own copy of everything, so a PR could weaken a gate written there. `quality` takes the factory's code from `main` and runs the PR's code only in the sandbox, as Karen's job does. `checks.yml` stays as it is.
- **`go-ahead` also needs `quality`.** It runs for every PR that changes an app, the owner's included, because nobody reads those either.
- **The runner runs the same stations on its own copy** after the checks pass, and gives their findings to the coder like the reviewer's. Most problems are fixed before a PR exists, so GitHub mostly confirms.
- **The tools live in the sandbox image,** pinned: cargo-mutants 27.1.0, cargo-llvm-cov 0.9.4, cargo-deny at its current version (looked up when the image is changed), and the `llvm-tools-preview` component. The advisory database is fetched in the sandbox's network step, next to the crates; the checks then run offline.
- **Coverage of changed lines** is our own small calculation: the changed line numbers from `git diff -U0`, the hit counts from `cargo llvm-cov --lcov`. Only lines that the tool counts as code take part.
- **The checklist writer has no tools at all.** It reads the documents in its prompt and answers; nothing to call, nothing to be steered by.
- **The UAT tester gets `call_app`, the same tool as Karen's,** on its own copy.
- **Contract tests run Schemathesis with `uvx` at a pinned version,** on the GitHub runner, against the contract copy, with the tester's login. The login is passed in the environment, never in a printed command.
- **`decide` gets everything it needs as arguments:** the checklist, Karen's report and each tester's result. It stays a pure function.
- **Models come from settings, never from code:** `.env` for the runner (`REVIEWER_MODEL`), repository variables for GitHub (`CHECKLIST_MODEL`, `UAT_MODEL`, `KAREN_MODEL`). All jobs on GitHub use Karen's OpenRouter key.
- **The watch window reads Azure's `Requests` metric** for the new version's name with the status category 5xx, every minute for 10 minutes. The deployer's role gets the one action to read metrics; setup adds it and the owner runs setup once.

## Directory tree
```
black-factory/
  .github/workflows/  ~ karen.yml (+ job quality, go-ahead needs it)  ~ deploy.yml
  image/sandbox/      ~ Dockerfile (pinned tools)
  src/black_factory/
    quality/          + mutation.py  coverage.py  dependencies.py  report.py
    rules/            ~ endpoints.py (+ spec and route rules)  ~ change.py (changed lines)
    agents/           + checklist.py  uat.py   ~ karen.py
      recipes/        + checklist.yaml  uat.yaml   ~ karen.yaml  karen_running.yaml
    gate/             + quality_job.py   ~ karen_job.py  go_ahead.py  rules_job.py
    deploy/           + contract.py  watch.py   ~ release.py  karen_check.py
    targets/          ~ target.py   container_apps/ ~ host.py  access.py
    runner/           ~ work.py
    commands/         ~ gate.py  deploy.py
    settings/         ~ app.py (coverage_floor)
  apps/notes-api/     ~ Cargo.toml ([lints])   + deny.toml
  tests/              mirrors src/black_factory/
```

**Who may import whom** (new package `quality`; the existing rules stay)
```
quality   -> sandbox, rules (changed lines)
gate      -> quality, agents, rules, github, sandbox, settings, tickets
runner    -> quality, agents, ...
deploy    -> quality is not needed; deploy -> agents, targets, github, gate
```

## Workflows
```
karen.yml (before the merge)
job        needs                 does
rules      -                     files, risks, + endpoint rule, + route rule
quality    rules                 + mutation, coverage, dependencies, lints, in the sandbox
karen      rules, quality        + checklist writer, then Karen with the quality report
go-ahead   rules, quality,       allowed(rules, quality, karen, human)
           karen, human-review

deploy.yml (after the merge)
stage      ~ four copies: karen try1, try2, contract, uat
karen      ~ contract tester, uat tester, checklist writer, Karen; any failure is a no
switch     ~ /health, then the watch window; 5xx moves traffic back
tidy       ~ switches four copies off
```

## Call tree
`+` new, `~` changed.
```
runner.work._Job.build_change
└─ ~ _check
     ├─ cargo.run_checks                              as today
     └─ + quality_job.run_stations(sandbox, diff, settings)
          ├─ + mutation.run_mutants                   report only
          ├─ + coverage.measure_changed_lines         blocks under the floor
          └─ + dependencies.audit                     blocks on a finding

commands.gate
├─ ~ gate rules     -> rules_job.check_rules
│                       ├─ + endpoints.unnamed_endpoints(openapi, spec)
│                       └─ + endpoints.unlisted_routes(sources, openapi)
├─ + gate quality   -> quality_job.judge_quality(main, head, app)     PR code in the sandbox only
├─ ~ gate karen     -> karen_job.judge_change
│                       ├─ + checklist.write_checklist(brief, "change")
│                       └─ ~ karen.inspect(brief, checklist, quality_text)
│                   -> ~ karen.decide(checklist, report, testers)
└─ ~ gate go-ahead  -> ~ go_ahead.allowed(+ quality)

commands.deploy
├─ ~ deploy stage   -> ~ release.stage                four copies
├─ ~ deploy karen   -> ~ karen_check.judge_running
│                       ├─ + contract.run_contract(copy, login, openapi)
│                       ├─ + uat.test_as_user(brief, copy.call_app)
│                       ├─ + checklist.write_checklist(brief, "running")
│                       └─ ~ karen.inspect_running(brief, checklist, tester reports)
│                   -> ~ karen.decide(checklist, report, testers)
├─ ~ deploy switch  -> ~ release.switch
│                       └─ + watch.watch_errors(target, app, new)
└─ ~ deploy tidy                                      four copies
```

## Files
```
src/black_factory/quality/mutation.py          NEW  cargo mutants --in-diff, read outcomes
src/black_factory/quality/coverage.py          NEW  cargo llvm-cov --lcov, changed-line share
src/black_factory/quality/dependencies.py      NEW  cargo deny check (offline)
src/black_factory/quality/report.py            NEW  StationResult, as text for coder, PR and Karen
src/black_factory/gate/quality_job.py          NEW  the stations for one app: runner and GitHub
src/black_factory/agents/checklist.py          NEW  the checklist writer
src/black_factory/agents/uat.py                NEW  the UAT tester
src/black_factory/agents/recipes/checklist.yaml NEW
src/black_factory/agents/recipes/uat.yaml       NEW
src/black_factory/deploy/contract.py           NEW  Schemathesis on the contract copy
src/black_factory/deploy/watch.py              NEW  5xx of one version over the window
src/black_factory/agents/karen.py              MOD  items carry the checklist id; decide covers all
src/black_factory/agents/recipes/karen*.yaml   MOD  prove the given list; may add K items
src/black_factory/rules/endpoints.py           MOD  + spec rule, + route rule
src/black_factory/rules/change.py              MOD  + changed line numbers per file
src/black_factory/gate/rules_job.py            MOD  uses the two new rules
src/black_factory/gate/karen_job.py            MOD  checklist first; quality report to Karen
src/black_factory/gate/go_ahead.py             MOD  quality is required
src/black_factory/deploy/release.py            MOD  four copies; watch after the switch
src/black_factory/deploy/karen_check.py        MOD  contract, UAT, checklist, Karen
src/black_factory/targets/target.py            MOD  + server_errors
src/black_factory/targets/container_apps/host.py   MOD  server_errors from Azure metrics
src/black_factory/targets/container_apps/access.py MOD  deploy role may read metrics
src/black_factory/runner/work.py               MOD  stations after the checks; findings to the coder
src/black_factory/commands/gate.py, deploy.py  MOD  gate quality; new arguments
src/black_factory/settings/app.py              MOD  coverage_floor, default 0.8
image/sandbox/Dockerfile                       MOD  pinned tools, llvm-tools
.github/workflows/karen.yml, deploy.yml        MOD  as above
apps/notes-api/Cargo.toml, deny.toml           MOD/NEW  lint set; audit settings (own PR)
tests/trial/                                   MOD  checklist, UAT and reviewer trials
tests/...                                      NEW  one per module
README.md                                      MOD  the stations
```

## Types and signatures
```python
# quality/report.py
class StationResult:
    station: str                       # "mutation", "coverage", "dependencies"
    passed: bool
    blocking: bool                     # mutation: False until the trials allow it
    text: str                          # what the coder, the PR and Karen read

# quality/mutation.py
def run_mutants(sandbox: Sandbox, diff: str) -> StationResult: ...
# quality/coverage.py
def measure_changed_lines(sandbox: Sandbox, changed: Mapping[str, set[int]],
                          floor: float) -> StationResult: ...
# quality/dependencies.py
def audit(sandbox: Sandbox) -> StationResult: ...

# gate/quality_job.py
def run_stations(sandbox: Sandbox, diff: str, changed: Mapping[str, set[int]],
                 settings: AppSettings) -> list[StationResult]: ...
def judge_quality(main: Path, head: str, app: str) -> list[StationResult]: ...

# rules/change.py
def changed_lines(repo: Path, main: str, head: str, app: str) -> dict[str, set[int]]: ...

# rules/endpoints.py
def unnamed_endpoints(openapi: Mapping[str, object], spec: str) -> list[str]: ...
def unlisted_routes(sources: Mapping[str, str], openapi: Mapping[str, object]) -> list[str]: ...

# agents/checklist.py
class ChecklistItem:  id: str; source: Literal["spec","design","plan","ticket"]
                      requirement: str; shows: str; quote: str
class Checklist:      items: tuple[ChecklistItem, ...]
class ChecklistBrief: spec: str; design: str; plan: str; goal: str; plan_item: str
def write_checklist(brief: ChecklistBrief, scope: Literal["change", "running"],
                    model: str, key: str) -> Checklist: ...

# agents/uat.py
class UatFlow:   name: str; result: Literal["works", "broken"]; evidence: str
class UatReport: flows: tuple[UatFlow, ...]; surprises: tuple[str, ...]
def test_as_user(brief: UatBrief, call_app: Tool, model: str, max_turns: int,
                 key: str) -> UatReport: ...

# agents/karen.py
class KarenItem:  ~ + id: str                   # a checklist id, or K1, K2 for her own
def inspect(brief, checklist: Checklist, evidence: str, sandbox, model, max_turns, key) -> KarenReport
def inspect_running(brief, checklist: Checklist, evidence: str, call_app, model, max_turns, key) -> KarenReport
def decide(checklist: Checklist, report: KarenReport, testers: Sequence[StationResult]) -> bool

# deploy/contract.py
def run_contract(url: str, login: str, openapi: Path) -> StationResult: ...
# deploy/watch.py
def watch_errors(target: Target, app: str, version: Version, minutes: int) -> int: ...

# targets/target.py
class Target(Protocol):
    ~ + def server_errors(self, app: str, version: Version, since: datetime) -> int: ...

# deploy/release.py
class Staged: new: Version; karen_copies: tuple[Version, Version]
              ~ + contract_copy: Version; uat_copy: Version

# settings/app.py
class AppSettings: ~ + coverage_floor: float = 0.8
```

## Pseudocode
```
decide(checklist, report, testers):
  no tester may have failed if it blocks
  every checklist id must be in the report
  every item in the report, checklist or K, must be proven, with evidence
  nothing may be in "unrequested"
  at least one item

measure_changed_lines(sandbox, changed, floor):
  run cargo llvm-cov --lcov over all tests (the binary is started by the tests)
  for each changed file: changed lines that lcov counts as code, and how many were hit
  no counted line changed -> passed, "nothing to measure"
  share = hit / counted; passed if share >= floor; text lists the lines never hit

karen job after the merge, per app:
  contract = run_contract(contract copy)         failed -> report, no go
  uat = test_as_user(uat copy)                    a broken flow -> report, no go
  checklist = write_checklist(documents of the merge commit, "running")
  report = inspect_running(..., evidence = contract.text + uat as text)
  go only if decide(checklist, report, [contract, uat as result])

switch(...), after the /health check passes:
  errors = watch_errors(target, app, new, 10)      reads 5xx of the new version each minute
  errors > 0 -> traffic back to before, ReleaseFailed "server errors after the switch"
```

## The checklist writer's instructions (summary)
- You list what must be true. You never see the code.
- Each item quotes the sentence of the spec, design, plan or ticket it comes from. No quote, no item.
- Only what can be shown: through code and tests (`change`), or through HTTP alone (`running`). Leave out what no caller can observe, such as what happens when the server stops.
- `change`: what the ticket's plan item asks for. `running`: every endpoint the spec names.

## The UAT tester's instructions (summary)
- You are a careful user of this app, not a reviewer. You see the spec and the ticket, never the code.
- Try the flows a user would: the ticket's goal first, then everyday use around it, then the obvious mistakes a user makes.
- Report each flow with the requests, the answers and `works` or `broken`. `broken` only when the spec or the ticket says otherwise; anything else you found odd goes in `surprises`.
- The app starts empty and nobody else uses it.

## Long-term cost
- **Likely next change: another app** -> its own `deny.toml` and lint set; the stations need no change.
- **Likely next change: a database** -> each tester's copy needs an empty database; `stage` already makes one copy per tester.
- **Likely next change: mutation blocking** -> one setting: `blocking=True`, once the trials allow it.
- **Quicker option rejected:** the new gates as steps in `checks.yml`. A PR could change its own gates there.
- **Refactors needed first:** none. `decide` changes its signature; its three callers change with it.
- **Debt accepted:** coverage is line coverage, not branch coverage; the route rule reads source as text.

## Slices
Each slice is its own branch and PR; the owner approves each. After each one I stop and show the result.

| Slice | Delivers | About | Needs credit |
|---|---|---|---|
| 1 | Endpoint rule and route rule in `gate rules` | 120 | no |
| 2 | Lints, coverage floor and dependency audit: sandbox tools, job `quality`, go-ahead, runner feedback | 250 | no |
| 3 | Mutation tester, report only | 150 | no |
| 4 | Checklist writer; Karen proves the list before and after the merge; `decide`; trials | 250 | **yes** |
| 5 | Minimal (2026-12-24): contract tester and UAT tester on their own copies; trials; budget $0.10 (live ticket and Karen's tries setting deferred) | 350 | **yes** |
| 6 | Watch window, the deploy role reads metrics | 150 | no |
| 7 | Reviewer on DeepSeek V4 Pro pinned to DeepSeek, with its trial and per-run cost read | 75 | **yes** |

The lint set in `apps/notes-api/Cargo.toml` and its `deny.toml` are app files: they go in a PR of their own before slice 2, so that slice 2's gates find the app passing.

### Slice 1: endpoint and route rules
- **Verify:** tests: an endpoint in `openapi.json` the spec doesn't name is blocked; the trial's `/notes/count` (in `main.rs`, not in `openapi.json`) is blocked; today's `notes-api` passes both.

### Slice 2: code-quality gates
- **Verify:**
  - the sandbox image builds with the pinned tools; the advisory database is fetched in the network step; checks run offline
  - coverage counts lines hit through the started binary: a test that never calls new code drops the share below the floor
  - today's `notes-api` passes all three, after the lint PR
  - a PR on GitHub shows the `quality` job, and `go-ahead` fails when it fails
  - a dependency with a known advisory is reported (a test with a fixture lockfile)

### Slice 3: mutation tester
- **Prove first:** `cargo-mutants` works with tests that start the binary, offline, within 10 minutes on a ticket's diff.
- **Verify:** a test that misses a changed line leaves a missed mutant in the report; the four good trial changes are measured, and the count of missed mutants is written into this plan; nothing blocks yet.

- **Result (2026-12-23):**
  - Proved: offline in the sandbox, tests that start the binary work; ticket #40's change (PR #42) took 29 s (3 mutants: 1 caught, 1 hung, 1 did not build).
  - Trials, each about 30 to 45 s:
    - **the four good changes: 0 missed mutants** (5 to 7 caught each), so the design's condition for blocking is met
    - bad changes: only "an endpoint nobody asked for" leaves missed mutants (2, on `count_notes`); the other four mistakes are about behaviour the tests already reach, which is Karen's and the UAT tester's job
  - Blocking stays off (`missed_mutants_block = false`) until the owner turns it on.

## Owner's decisions, 2026-12-23
- Trials: cap about $2 with the cheaper paths (rotated checklists, one reviewer run per change first).
- Checklist writer on DeepSeek V4.1 Flash, not V4 Pro.
- Missed mutants block (black-factory PR #53, merged after setup is rerun).
- The watch-window drill on prod runs after setup is rerun.
- After the second FinOps review: slice 7 shrunk to one pass; the cheapest dated versions (`v4.1-flash-1214` for the checklist writer and the UAT tester, `v4-pro-0813` for the reviewer); the cap split runner $1.70, Karen $0.30.
- After the third: slice 7's live ticket priced as one try (coder 3, reviewer 2), its guard lowered to $0.08 a reviewer run, and the runner key's remainder read before the live ticket; the key split stays.
- After the fourth: `1214` keeps its place for the checklist writer and the UAT tester, with `:floor` (its listed price rose to $0.15 / $0.60); the reviewer is pinned to DeepSeek's endpoint by the provider order in its requests; the UAT trial runs 6 times, not 10; the keys are split runner $1.85, Karen $0.15; the reviewer's PC trials run off-peak only.
- After the fifth: live tickets priced as the runner works (coder up to 4 runs a try); one try only, the runner stopped before a second; keys runner $1.90, Karen $0.10.
- After the sixth: Karen's tries become a runner setting, 1 for live tickets; runner key $1.96 (cap about $2.06); slice 7's live ticket off-peak; the trial code reads each reviewer run's cost.
- After the seventh: Karen pinned with `:floor` (Venice fp8 today) in `KAREN_MODEL` and the trials; reviewer trials one at a time, none within 1 hour of a peak window.
- After the approval: one key for both roles for now (the runner's and Karen's `.env` entries hold the same key; split later). Its limit is $5 with $0.44 left on 2026-12-23: enough for slice 4 (high $0.21), not for slices 5 and 7. The owner tops up before slice 5; the $0.50 check before each live ticket stays. *(Superseded 2026-12-24 by slice 5's minimal version: it runs on the $0.22 left, and the tries setting waits for the first live ticket.)*

## Progress and deviations
- **Slice 1:** merged (black-factory PR #47).
- **Lint PR:** merged (PR #48). It also gave `notes-api` a clean shutdown on SIGTERM, so coverage gets the started server's counts. The test copy of the app has the same shutdown and its own `deny.toml`.
- **Slice 2:** merged (PR #49). Deviations:
  - `export_app` moved from `karen_job` to `repo/workspace.py`, because both jobs use it.
  - The `quality` job runs coverage and the audit; the stricter lints are enforced by the existing clippy in `checks` and in the runner.
  - The stations run in two sandboxes: one with the network (crates, advisory database), one without (anything that runs the app's code).
- **Slice 3:** merged (PR #51). Deviations:
  - cargo-mutants is built from source in the image (`cargo install --locked`), because its prebuilt file needs glibc 2.39 and the image has 2.36.
  - `run_stations(work, app, diff, settings)` takes git's diff instead of the changed lines; `rules/change.app_diff` gives the mutation tester the app's part with paths inside the app.
  - `Sandbox.run` takes an optional `stdin`, to hand the diff in.
  - App setting `missed_mutants_block` (default off) is the one switch for blocking.
  - A mutant that makes the tests hang counts as noticed.
  - Report-only results are printed in the `quality` job's log; they are not yet given to the coder or posted on the PR (Karen reads them from slice 4).

- **Slice 6:** merged (PR #52); setup rerun 2026-12-23, the deploy role reads metrics; done before slices 4, 5 and 7 because it needs no credit. Proved first: the `Requests` metric splits by `revisionName` and `statusCodeCategory`, the category is `5xx`, and requests show up about 100 s late (6 of 7 probe requests counted). Deviations:
  - The watch reads for 3 minutes past the 10-minute window, because counts arrive late; the switch job may run 30 minutes.
  - If the counts cannot be read, traffic moves back: a version that cannot be watched does not keep the traffic.
  - Setup now updates an older deploy role (`role_current`, `write_role`) instead of only creating one; the owner reruns setup once.
  - `watch_errors` takes a small `ErrorCounts` protocol and an injectable `sleep`, for tests.
  - Still to do: the drill from the PC (a version that answers 500 after the switch is moved back), after setup is rerun.
- **Slice 4:** PR #54 open, all checks pass; waits for the owner's review. Repo variable `CHECKLIST_MODEL` set to `deepseek/deepseek-v4.1-flash-1214:floor` (2026-12-24). Diff: src +428/-66, tests +525/-121 (the trial included). Trials with Karen on `qwen/qwen4-35b-a3b:floor`:
  - Before the merge: 16 of 18 right; both wrong answers were no to good changes. Karen's own items failed on a conflict between `design.md` ("Errors are JSON objects") and the spec (a malformed body gets the framework's plain-text answer). After the fix, 13 of 13 right; the rerun was stopped by low memory on the PC with 5 runs left.
  - After the merge: 9 of 10 twice, then 10 of 10. The writer listed the port (no request reaches it), and Karen once filled the app before checking the empty list; one line in each recipe fixed them.
  - Checklists: 16 lists of 16 to 32 items, no quote not in the documents. Two lists of the same documents share only 5 to 14 of their quotes.
  - Spend: about $0.22 of the slice's $0.25 (the shared key has $0.22 left).
  - The first-run provider check on OpenRouter's activity page is the owner's; the cost per run matched the cheap providers.
- Slice 4 deviations:
  - The after-merge writer gets the built endpoints from `openapi.json` (`listed_endpoints`); otherwise it lists spec endpoints not built yet.
  - The `quality` job's results reach Karen as a job output; `human-review` now also needs `quality`.
  - Writer timeout 300 s; Karen job timeouts 85 min (before the merge) and 70 min (after).
  - New module `commands/models.py` for the two model arguments; an empty model fails the job.
  - Goose still offers the writer `load_skill` (it always does); the writer has no tool of its own.
  - Trial fixes: the trial's good app keeps the clean shutdown from PR #48; `score.py` prints UTF-8.
  - The `design.md` fix is its own PR (#55), as the rules require for approved documents.
- **Slice 5 (minimal):** PR #58 open; with it, #56 (stricter `openapi.json`) and #57 (notes-api refuses a list as a note), to merge first. Diff: src and workflow +304/-33, tests +571/-83 (the trial included). `UAT_MODEL` set in `.env` and on GitHub to `deepseek/deepseek-v4.1-flash-1017:floor`.
  - Contract trial (free): the good app passes 3 of 3; caught empty text, white-space text, wrong status; missed "newest first" (order cannot be said in `openapi.json`).
  - UAT, first run alone on the good app: 12 flows working, 6 surprises, $0.0008.
  - After the merge, testers then Karen, 5 changes: 4 of 5 right. Karen and the UAT tester were right on all 5; the miss was the contract tester failing the good app on a real mismatch it found by fuzzing: serde read `["milk"]` as a note. Fixed in #57 and in the trial app; the contract trial was then rerun (above). The paid batch was not rerun: spend so far plus its high would pass the $0.10 cap.
  - Spend: $0.031 of the slice's $0.10 (the shared key has $0.19 left).
- Slice 5 deviations:
  - `try_as_user` instead of the plan's `test_as_user`: pytest would collect a function whose name starts with `test`.
  - `run_contract(app: AppClient, openapi: str)`: it takes the copy and the file's text; `AppClient` exposes `url` and `login` for it.
  - `judge_running` takes `Copies` (Karen's tries, contract, uat) and the UAT model; the UAT model is its own argument (`add_uat_model_argument`), since only the job after a merge has a UAT tester.
  - Schemathesis fuzzes until `--max-time`, so a run takes the whole limit: cut from 5 to 2 minutes (about 15,000 requests).
  - The trial's good `openapi.json` is strict as well; `karen-running` runs each change once with three containers.
  - One UAT try per release (no retry); a crash is a failed tester.
  - Five leftover trial containers from runs killed for low memory were removed; they broke two Goose tests.
  - Bug from slice 3, found by #56 and #57: with nothing to mutate, cargo-mutants writes no lists, and the station counted each missing list's error line as a mutant (one phantom "missed"). Fixed in #59, to merge before #56 and #57 (re-run their `quality`).

### Slice 4: checklist and Karen on the list
- **Verify:**
  - tests: `decide` says no when an id is missing, when a K item is not proven, when a blocking station failed
  - trials (both, before and after the merge): good changes approved, every planted mistake caught; how much two checklists of the same documents differ; how many items the writer invents
  - the checklist is posted with Karen's report

### Slice 5: contract and UAT testers
- **Prove first:** today's `notes-api` passes the chosen Schemathesis checks with zero failures.
- **Verify:**
  - the contract tester finds the planted mistakes that `openapi.json` describes (the wrong status code, the white-space text)
  - UAT trial: the good app passes twice; each planted mistake that shows in use is broken in its report
  - live: a ticket's release shows four copies, both reports on the PR, then Karen
- **Minimal version (owner, 2026-12-24: "just add minimal contract and uat tester"):**
  - Proved first (free, on the PC, Schemathesis 4.36.5, today's `notes-api` in Docker):
    - all checks: 5 failures, every one a gap in `openapi.json`, not a bug: the framework's 400 for an unreadable body or id is not listed; its 422 for a missing field is plain text; the schema allows an empty text and ids above the app's u64
    - the four checks `not_a_server_error`, `response_schema_conformance`, `negative_data_rejection`, `unsupported_method` pass, but cannot catch the planted mistakes: an empty or white-space text is valid in today's schema
    - all checks with a stricter `openapi.json` (text `pattern: "\\S"`, id `maximum` u64, the framework's 400/415 and plain-text 422 listed): zero failures
  - In:
    - `notes-api/openapi.json` made stricter as above: its own PR, merged before the slice 5 PR. Not a `ticket/` branch, so the owner reviews it and Karen sees it only after the merge, in its release (checklist + Karen, about $0.003, high $0.005, counted below)
    - `deploy/contract.py`: `run_contract(url, login, openapi) -> StationResult`, blocking. `uvx schemathesis@4.36.5`, all checks, phases examples, coverage and fuzzing (no stateful), 30 examples at most, `--max-time` 300 s. The login only in the environment, read by a `schemathesis.toml` (`Bearer ${...}`); any exit code but 0 fails
    - `agents/uat.py` + `recipes/uat.yaml` (10-minute timeout): `test_as_user(brief, call_app, model, max_turns, key) -> UatReport` (flows works/broken, evidence); a broken flow fails a blocking `StationResult`
    - two more copies in `stage` (`-contract`, `-uat`); `deploy` passes them between jobs and `tidy` turns them off
    - `judge_running` runs contract, UAT and the checklist writer in parallel, then Karen; the testers' text given to Karen is capped at about 3k tokens (failures and broken flows in full, one line for each passing flow); their results go to `decide`
    - `UAT_MODEL` = `deepseek/deepseek-v4.1-flash-1017:floor` in both `.env` (PC trials) and the repo variable (GitHub release), both set 2026-12-24 (owner: "use .env"; the coder's model, not 1214). Its first UAT run, on the good app, cost $0.0008
    - trials on the PC: contract on the good app and each planted mistake (free); UAT 6 runs (the first alone); Karen after the merge with both reports, 5 runs: `score.py` gets a count argument so the batch is exactly 5, checked before it starts
  - Deferred, not dropped: the live ticket (the shared key has $0.22, below the $0.50 guard) and the Karen-tries setting (needed before any live ticket)
  - Time inside the one-hour login: contract (5 min), UAT (10 min) and the checklist writer (2 × 5 min) in parallel, then Karen 2 × 20 min (unchanged): about 50 min plus about 5 min of setup. The job timeout stays 70 min
  - Size: about 350 code and 400 test lines expected, 450 / 550 high (slice 4 came in at 1.7x its estimate)
  - Cost, slice budget $0.10 on the shared key ($0.22 left): UAT 6 × $0.0036 (high $0.007, 1017's price), Karen 5 × $0.0034 (slice 4's measured rate), 5 checklists × $0.0006, the openapi release $0.003; with reruns as in slice 4: $0.04 low, $0.06 expected, $0.15 high
  - Hard stop: read the key's usage before the first trial and after each batch (UAT first, then Karen, only after the UAT recipe is settled). Read it once more before the openapi PR merges, so its release counts. Start a batch only if spend so far plus that batch's high stays at or under $0.10; stop and ask once spend since the start reaches $0.08. No batch is rerun without asking. The first UAT run is a measured stop: over $0.005, stop and ask before the other 5

### Slice 6: watch window
- **Prove first:** Azure's `Requests` metric, split by version and status category, can be read by the deployer within the window; the name of the 5xx category.
- **Verify:** tests with a fake host: errors move traffic back, none leave it; drill from the PC: a version that answers 500 on one path after the switch is moved back.

### Slice 7: reviewer on DeepSeek V4 Pro
- **Prove first:** Goose passes OpenRouter's provider order (`deepseek`, no fallbacks) with the reviewer's requests; the activity page shows DeepSeek as the billed provider.
- **Verify:** the reviewer's answer format holds through Goose in 5 of 5 runs; its trial on the planted mistakes is at least as good as Qwen's.

## To watch while building
- How long the `quality` job takes; if over 15 minutes, mutation runs only on files the diff touched and only on the runner.
- Whether a second checklist differs enough to flip a verdict; if so, the checklist of the PR is kept and reused after the merge for the same plan item.
- The OpenRouter balance before slices 4, 5 and 7.

## Size and cost
Revised 2026-12-23 after four FinOps reviews and the owner's decisions: cap $2.00, the cheaper paths, slice 7 in one pass, the UAT trial in 6 runs, providers pinned, V4 Pro trials off-peak.

- **Models and providers** (OpenRouter, per 1M tokens in / out, checked 2026-12-23 13:18 UTC):
  - UAT tester (2026-12-24): `deepseek/deepseek-v4.1-flash-1017:floor`, cheapest today Relace $0.02 / $0.50 (Wafer next); the first-run provider check compares against that. Ceiling without the owner's yes: about $0.086.
  - checklist writer: `deepseek/deepseek-v4.1-flash-1214:floor`. `:floor` sends each request to the cheapest provider, today Relace at $0.02 / $0.10 (quantization not stated). The model's listed price is $0.15 / $0.60; providers range up to $0.90 / $3.65.
  - reviewer: `deepseek/deepseek-v4-pro-0813` on DeepSeek's own endpoint, $0.66 / $1.98 (cache read $0.022); $1.32 / $3.96 on weekdays 01:00-04:00 and 06:00-10:00 UTC. Pinned by sending OpenRouter's provider order (`deepseek`, no fallbacks) with the reviewer's requests: a small code change in slice 7, proved first.
  - coder, unchanged: `deepseek/deepseek-v4.1-flash-1017`, $0.098 / $0.294 (DeepInfra).
  - Karen: `qwen/qwen4-35b-a3b:floor`, $0.02 / $0.15 at the cheapest provider (today Venice, fp8). Her requests carry tools, so without `:floor` OpenRouter orders providers by tool-use quality, and half of them charge $0.06 / $0.36. The owner sets the repo variable `KAREN_MODEL` to this id; the PC trials take the same id. Slice 4's trials measure Karen on this provider.
  - The settings `CHECKLIST_MODEL`, `UAT_MODEL` and `REVIEWER_MODEL` hold these exact ids.
  - After the first run of each role, the billed provider and cost are read on OpenRouter's activity page (see the stop under the slice 7 guards). `:floor` on 1214 ties today between Relace and PrimaLabs (mxfp4), so either may bill. The coder's "DeepInfra" is a reference price; its routing is not pinned.
- **Lines:** merged so far (slices 1, 2, 3, 6 and the lint PR) 754 code and 704 tests. Left: slice 4 about 250 + 300, slice 5 about 350 + 400 (minimal; the tries setting deferred), slice 7 about 75 + 70 (with the provider order and the per-run cost read). Total about 1,460 code and 1,380 tests (high 2,000 each).
- **Per run, expected tokens in/out and cost:** Karen 80k/5k = $0.0024; checklist writer 20k/2k = $0.0006; UAT tester 80k/4k = $0.002; reviewer 70k/5k = $0.056 off-peak (high 150k/8k = $0.115); coder 400k/20k = $0.045. Turn caps: 60 for Karen, the UAT tester, the reviewer (fixed in the code) and the trials; the app's `max_turns` (80) for the coder. Reasoning tokens are billed as output and are inside these output counts.
- **Trials, per slice.** Passes for the trial runs of slices 4 and 5: low 0.7, expected 1.5 (prompt tuning, failed runs), high 2 with 1.5x tokens. Slice 7 is one pass only; a rerun needs the owner. Each live ticket is one try, priced as the runner works (`runner/work.py`): coder 3 runs expected, 4 high (first run, up to 2 fixes after review, 1 after failed checks); reviewer 2.

| Slice | Runs | Trial pass + live try | Low / expected / high | Budget, runner key | Budget, Karen key |
|---|---|---|---|---|---|
| 4 | Karen 28 (9 changes x 2 before the merge, 5 x 2 after); checklists 8 (4 per scope, rotated across the changes) | $0.07 | $0.05 / $0.11 / $0.21 | $0.25 | none |
| 5 (minimal, 2026-12-24) | UAT 6 (the good app twice, each planted mistake that shows in use once); Karen 5 with the testers' reports; the openapi PR's release; live ticket deferred | $0.05 | $0.03 / $0.05 / $0.11, hard stop at $0.08 | $0.10 | $0.00 |
| 7 | reviewer 9 (one per change, no second runs); live ticket, one try: coder 3 (4 high), reviewer 2, then on GitHub 2 checklists and Karen 4 | $0.50 + $0.26 | $0.53 / $0.77 / $1.29 | $1.31 | $0.05 |
| **Total** | | | **$0.61 / $0.93 / $1.61** | **$1.66** | **$0.05** |

- **High case per key:** runner about $1.86 of $1.96 (5% headroom; the run that crosses the $0.08 guard is counted at its high, $0.115); Karen about $0.035 of $0.10 ($0.075 if `:floor` falls back to the list price). The checklist writer, the UAT tester and Karen have no peak pricing on their providers, so the GitHub side cannot drift with the hour.
- **Slice 7 guards:**
  - PC trials of the reviewer run only off-peak: on weekends, or on weekdays outside 01:00-04:00 and 06:00-10:00 UTC (06:30-09:30 and 11:30-15:30 IST). No reviewer trial run starts within 1 hour of a peak window, and slice 7's live ticket starts off-peak with the same margin.
  - Slice 7's reviewer trials run one at a time (the trial code's `_AT_ONCE` is 2 today), so each cost read covers one run and only one run is in flight when the guard trips.
  - Every reviewer run's cost is read: slice 7 adds a key-usage read before and after each run to the trial code (`tests/trial/`, about 15 lines). Any run over $0.08 stops the slice and I ask; that run is already paid, so it is priced at its high.
  - Before each live ticket (slices 5 and 7), I read the runner key's `limit_remaining`; under $0.50 (one try's high), I stop and ask.
  - One try only: slice 5 makes the number of Karen tries a runner setting (today `_KAREN_TRIES = 2` in `runner/work.py`; about 10 lines and a test) and the live tickets run with 1. After Karen's no, the runner stops and I ask the owner. *(Superseded 2026-12-24 by slice 5's minimal version: it runs on the $0.22 left, and the tries setting waits for the first live ticket.)*
  - The first run of each role is a stop, not only a restatement: if the activity page shows a checklist or UAT run billed above the cheapest provider's price, a Karen run billed above $0.02 / $0.15, or a reviewer run not on DeepSeek, the slice stops and I ask.
- **Cost per ticket after slice 7:** about 10 cents expected off-peak (low 5, high about 47; at peak up to about 93): 2 checklists $0.001, reviewer 1 to 4 rounds (2 per try, 2 tries) $0.06 to $0.22, UAT $0.002, Karen as today. Live tickets cannot be kept off-peak.
- **Azure:** 2 extra copies per release and the 13-minute watch, about $0.03 per release at 0.5 vCPU and 1 GiB, expected to stay inside the monthly free grant; metric reads are free at this volume.
- **GitHub:** runner minutes (mutation, coverage, the 13-minute watch) are free only while the repo is public.
- **Build:** $0 in money, on the owner's Claude Code subscription (the one these sessions run on); about 30M tokens for the three slices left, mostly cache reads.
- **Budget and enforcement:**
  - Two OpenRouter keys: the runner's (`.env` `OPENROUTER_API_KEY`: trials on the PC, the coder and the reviewer) and `KAREN_OPENROUTER_KEY` (the GitHub jobs: checklists, Karen, UAT).
  - The owner tops up and sets each key's credit limit: runner $1.96, Karen $0.10 (cap about $2.06). After setting each, I read the key's `limit_remaining`, since a limit may count usage already on the key, and raise it with the owner if it is short.
  - Spend is checked after every trial batch against the slice budget; at a slice budget I stop and ask.

## FinOps review (2026-12-24, finops-review)
Verdict: APPROVED
Scope: slice 5 "Minimal version" only, round 3: does the UAT model change (`deepseek/deepseek-v4.1-flash-1214:floor` -> `deepseek/deepseek-v4.1-flash-1017:floor`, owner) move the verdict? It does not. Round 2 (APPROVED, issues 1-7) and round 1 are in git history.
Estimate (low / expected / high): lines 500/750/1,000 (unchanged); tokens (OpenRouter) 1.5M/2.6M/6.3M (unchanged: same runs, same token counts); cost $0.03/$0.06/$0.19 with reruns. Without the owner's yes, the most that can be spent is about $0.086 (was $0.08).
Budget: $0.10 for this slice, on the one shared key; spent so far $0.0008 (the first UAT run). The ceiling without asking, $0.086, stays under the cap; the high case with reruns ($0.19) needs the owner's yes for every rerun, as before. The rule "start a batch only if spend so far plus that batch's high stays at or under $0.10" still holds at each step (before the Karen batch, worst case about $0.047 spent + $0.040 batch high = $0.087).
Prices: per 1M tokens in/out, cheapest endpoints (https://openrouter.ai/api/v1/models/<id>/endpoints, checked 2026-12-24 10:43 UTC): deepseek/deepseek-v4.1-flash-1017 $0.02/$0.50 (Relace), next $0.04/$0.30 (Wafer mxfp4), $0.045/$0.25 (Ambient fp4); deepseek/deepseek-v4.1-flash-1214 $0.02/$0.10 (PrimaLabs mxfp4, Relace), unchanged; qwen/qwen4-35b-a3b $0.02/$0.15 (Venice fp8), unchanged.
How I got the numbers:
- UAT run on 1017 at Relace: 80k/4k = $0.0036 (the plan's $0.002 was 1214's price); high 150k/8k = $0.007. Output costs 5x 1214's, so long answers cost more. At Wafer or Ambient (if Relace is busy) about the same: 150k/8k = $0.008 / $0.009.
- Measured: the first run cost $0.0008, under the $0.005 stop, so the batch may go on. A short first run may understate later ones, so the high stays token-based.
- Low: UAT 6 x $0.0008, Karen 5 x $0.0034, checklists 5 x $0.0006, release $0.004 = $0.03.
- Expected: UAT 9 x $0.002 (between measured and 80k/4k), Karen 7.5 x $0.0046, checklists 7.5 x $0.0006, release $0.004 = $0.06, unchanged.
- High, with reruns: UAT 13 x $0.007 ($0.091, was $0.049), Karen 11 x $0.007 ($0.077), checklists $0.010, release $0.011 = $0.19 (was $0.15).
- Ceiling without asking: spent $0.0008 + UAT 5 x $0.007 ($0.035, was 6 x $0.005) + Karen 5 x $0.007 ($0.035) + checklists $0.0045 + release $0.011 = $0.086.
Issues (none block; fix them in the plan before the next batch, no re-review needed):
1. The slice-5 cost line still prices UAT at $0.002 a run (1214's price). On 1017 it is $0.0036 expected, $0.007 high. -> Restate: UAT 6 x $0.0036; ceiling about $0.086.
2. "Models and providers" still names 1214 for the UAT tester, and the first-run provider stop compares against "the cheapest provider's price". -> Name 1017:floor for the UAT tester, with Relace $0.02/$0.50 as the price the activity page is checked against (Wafer $0.04/$0.30 also acceptable as `:floor`'s next pick).
3. Where the id lives: the owner set `UAT_MODEL` in `.env` ("use .env"); the plan line says repo variable. The PC trials read `.env`, the GitHub release reads the repo variable. -> State that both hold `deepseek/deepseek-v4.1-flash-1017:floor`, or which one is still to set.
Cheaper path: none found over 20%. Going back to 1214:floor saves about $0.0016 a UAT run at 80k/4k, about $0.008 over the 5 runs left (about 13% of the expected); the owner chose 1017.
